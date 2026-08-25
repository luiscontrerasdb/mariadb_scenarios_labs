#!/usr/bin/env bash
# Created by Luis Contreras
# ansible_mariadb — single entry point for all lab scenarios.
# Catalog: vars/lab_menu.yml
#
# Usage:
#   ./mariadb-lab.sh                 # interactive menu
#   ./mariadb-lab.sh -c P            # run scenario P (non-interactive)
#   ./mariadb-lab.sh -c C --mes 10.5 # older MES series + scenario
#   ./mariadb-lab.sh -c SSHKEYS -y   # deploy+validate lab SSH keys
#   ./mariadb-lab.sh -c REMOVE --destroy
#   ./mariadb-lab.sh --list
#   ./mariadb-lab.sh --check         # validate catalog vs playbook files
#
# Interactive: group menu option "o" = MariaDB ENT OLD Versions
#   (pick 10.2-10.6, then curated scenario; passes -e mariadb_server_version=...)
#
# Extra ansible-playbook args after -- :
#   ./mariadb-lab.sh -c A -- -vv
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd -P)"
cd "${ROOT}"
export LAB_CONTROL_QUIET=1
# shellcheck source=lib/control_node.env.sh
source ./lib/control_node.env.sh

MENU_YAML="${ROOT}/vars/lab_menu.yml"
PLAYBOOK_DIR="${ROOT}/playbooks"
LOG_DIR="${ROOT}/logs"
LAB_MENU_CREDIT="Created by Luis Contreras"

CHOICE=""
MES_VERSION=""
LIST_ONLY=0
CHECK_ONLY=0
DESTROY=0
YES=0
EXTRA_ARGS=()

usage() {
  cat <<EOF
Created by Luis Contreras

Usage: ./mariadb-lab.sh [options] [-- ansible-playbook-args...]

Options:
  -c, --choice ID   Scenario id (A-Z, USERS, AB-AD, CREATE, SSHKEYS, VERIFY, REMOVE).
  --mes VER         Pin MariaDB Enterprise series (e.g. 10.5, 10.6).
                    Passes -e mariadb_server_version=VER (default lab stays 11.4).
  -l, --list        Print catalog and exit
  -k, --check       Validate catalog playbooks exist; exit non-zero if gaps
  -d, --destroy     For REMOVE: pass -e remove_vms_destroy=true
  -y, --yes         Skip confirmation prompt
  -h, --help        This help

Interactive: choose a group number, then a scenario id.
Use "o" for MariaDB ENT OLD Versions (10.2-10.6, then a curated scenario).

Examples:
  ./mariadb-lab.sh
  ./mariadb-lab.sh --list
  ./mariadb-lab.sh -c A -y
  ./mariadb-lab.sh -c C --mes 10.5 -y
  ./mariadb-lab.sh -c SSHKEYS -y
  ./mariadb-lab.sh -c REMOVE --destroy -y
  ./mariadb-lab.sh -c A -- -vv
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--choice) CHOICE="${2:-}"; shift 2 ;;
    --mes) MES_VERSION="${2:-}"; shift 2 ;;
    -l|--list) LIST_ONLY=1; shift ;;
    -k|--check) CHECK_ONLY=1; shift ;;
    -d|--destroy) DESTROY=1; shift ;;
    -y|--yes) YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; EXTRA_ARGS+=("$@"); break ;;
    *)
      echo "ERROR: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

die() { echo "ERROR: $*" >&2; exit 1; }
ok() { echo "OK: $*"; }
warn() { echo "WARNING: $*" >&2; }

[[ -f "${MENU_YAML}" ]] || die "missing catalog ${MENU_YAML}"
command -v python3 >/dev/null 2>&1 || die "python3 is required to read ${MENU_YAML}"
command -v ansible-playbook >/dev/null 2>&1 || die "ansible-playbook not found in PATH"

# Prefer Ansible's interpreter (ships PyYAML); fall back to python3
MENU_PYTHON=""
_apb="$(command -v ansible-playbook)"
if [[ -n "${_apb}" ]]; then
  _shebang="$(head -1 "${_apb}" | sed 's/^#![[:space:]]*//')"
  if [[ -x "${_shebang}" ]] && "${_shebang}" -c 'import yaml' >/dev/null 2>&1; then
    MENU_PYTHON="${_shebang}"
  fi
fi
if [[ -z "${MENU_PYTHON}" ]]; then
  if python3 -c 'import yaml' >/dev/null 2>&1; then
    MENU_PYTHON="python3"
  else
    die "PyYAML required (install via Ansible, or: pip3 install pyyaml)"
  fi
fi

# Flatten catalog → TSV: id|playbook|title|vms|starts_from|helper|group
load_menu_tsv() {
  "${MENU_PYTHON}" - "${MENU_YAML}" <<'PY'
import sys
try:
    import yaml
except ImportError as e:
    print("ERROR: PyYAML required (usually installed with Ansible):", e, file=sys.stderr)
    sys.exit(1)

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    data = yaml.safe_load(f)

groups = data.get("groups") or []
seen = set()
for g in groups:
    gname = g.get("name") or ""
    for it in g.get("items") or []:
        sid = str(it.get("id", "")).strip()
        pb = str(it.get("playbook", "")).strip()
        title = str(it.get("title", "")).replace("|", "/")
        vms = str(it.get("vms", "")).replace("|", "/")
        starts = str(it.get("starts_from", "")).replace("|", "/")
        helper = "1" if it.get("helper") else "0"
        if not sid or not pb:
            print(f"ERROR: catalog item missing id/playbook in group {gname}", file=sys.stderr)
            sys.exit(1)
        key = sid.upper()
        if key in seen:
            print(f"ERROR: duplicate id {sid}", file=sys.stderr)
            sys.exit(1)
        seen.add(key)
        print("|".join([sid, pb, title, vms, starts, helper, gname]))
PY
}

MENU_TSV="$(load_menu_tsv)" || exit 1
[[ -n "${MENU_TSV}" ]] || die "empty lab menu catalog"

# old_enterprise block from catalog → versions TSV (one per line) and allowed ids
load_old_versions() {
  "${MENU_PYTHON}" - "${MENU_YAML}" <<'PY'
import sys
import yaml
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    data = yaml.safe_load(f) or {}
oe = data.get("old_enterprise") or {}
for v in oe.get("versions") or []:
    print(str(v).strip())
PY
}

load_old_scenario_ids() {
  "${MENU_PYTHON}" - "${MENU_YAML}" <<'PY'
import sys
import yaml
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    data = yaml.safe_load(f) or {}
oe = data.get("old_enterprise") or {}
for sid in oe.get("scenario_ids") or []:
    print(str(sid).strip())
PY
}

old_enterprise_title() {
  "${MENU_PYTHON}" - "${MENU_YAML}" <<'PY'
import sys
import yaml
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    data = yaml.safe_load(f) or {}
oe = data.get("old_enterprise") or {}
print(oe.get("title") or "MariaDB ENT OLD Versions")
PY
}

OLD_VERSIONS="$(load_old_versions)" || true
OLD_SCENARIO_IDS="$(load_old_scenario_ids)" || true
OLD_TITLE="$(old_enterprise_title)"

is_old_scenario_id() {
  local want="$1" sid
  want="$(printf '%s' "${want}" | tr '[:lower:]' '[:upper:]')"
  while IFS= read -r sid; do
    [[ -z "${sid}" ]] && continue
    if [[ "$(printf '%s' "${sid}" | tr '[:lower:]' '[:upper:]')" == "${want}" ]]; then
      return 0
    fi
  done <<<"${OLD_SCENARIO_IDS}"
  return 1
}

is_old_version() {
  local want="$1" v
  while IFS= read -r v; do
    [[ -z "${v}" ]] && continue
    if [[ "${v}" == "${want}" ]]; then
      return 0
    fi
  done <<<"${OLD_VERSIONS}"
  return 1
}

lookup_row() {
  local want="$1" line id
  want="$(printf '%s' "${want}" | tr '[:lower:]' '[:upper:]')"
  while IFS= read -r line; do
    id="${line%%|*}"
    if [[ "$(printf '%s' "${id}" | tr '[:lower:]' '[:upper:]')" == "${want}" ]]; then
      printf '%s\n' "${line}"
      return 0
    fi
  done <<<"${MENU_TSV}"
  return 1
}

# Unique groups in catalog order → "index|name|count" (1-based index)
list_groups_rows() {
  local line gname last="" n=0 count=0
  while IFS= read -r line; do
    gname="${line##*|}"
    if [[ "${gname}" != "${last}" ]]; then
      if [[ -n "${last}" ]]; then
        printf '%s|%s|%s\n' "${n}" "${last}" "${count}"
      fi
      last="${gname}"
      n=$((n + 1))
      count=1
    else
      count=$((count + 1))
    fi
  done <<<"${MENU_TSV}"
  if [[ -n "${last}" ]]; then
    printf '%s|%s|%s\n' "${n}" "${last}" "${count}"
  fi
}

group_name_by_index() {
  local want="$1" idx name count
  while IFS='|' read -r idx name count; do
    if [[ "${idx}" == "${want}" ]]; then
      printf '%s\n' "${name}"
      return 0
    fi
  done < <(list_groups_rows)
  return 1
}

# Like lookup_row, but only matches rows whose group equals $2
lookup_row_in_group() {
  local want="$1" gwant="$2" line id pb title vms starts helper gname
  want="$(printf '%s' "${want}" | tr '[:lower:]' '[:upper:]')"
  while IFS= read -r line; do
    IFS='|' read -r id pb title vms starts helper gname <<<"${line}"
    [[ "${gname}" == "${gwant}" ]] || continue
    if [[ "$(printf '%s' "${id}" | tr '[:lower:]' '[:upper:]')" == "${want}" ]]; then
      printf '%s\n' "${line}"
      return 0
    fi
  done <<<"${MENU_TSV}"
  return 1
}

# Hint shown under a cleared interactive screen (e.g. invalid choice)
MENU_HINT=""

# Clear terminal before redrawing interactive menus (no-op if not a TTY)
clear_screen() {
  if [[ -t 1 ]]; then
    printf '\033[H\033[2J'
  fi
}

_print_menu_hint() {
  if [[ -n "${MENU_HINT}" ]]; then
    echo
    echo "WARNING: ${MENU_HINT}"
    MENU_HINT=""
  fi
}

_print_menu_credit() {
  echo " ${LAB_MENU_CREDIT}"
}

print_group_menu() {
  local idx name count
  clear_screen
  echo "============================================================"
  echo " ansible_mariadb  (control=${LAB_CONTROL_DETECTED})"
  _print_menu_credit
  echo " Catalog: vars/lab_menu.yml"
  echo " Default MES: group_vars (usually 11.4)"
  echo "============================================================"
  while IFS='|' read -r idx name count; do
    printf "  %-3s %-32s (%s)\n" "${idx}" "${name}" "${count}"
  done < <(list_groups_rows)
  echo
  printf "  %-3s %s\n" "o" "${OLD_TITLE} (pick 10.2-10.6, then lab)"
  echo
  echo "  q   Quit"
  echo "============================================================"
  _print_menu_hint
}

print_old_version_menu() {
  local i=1 v
  clear_screen
  echo "============================================================"
  echo " ${OLD_TITLE} - pick MES series"
  _print_menu_credit
  echo " Passes -e mariadb_server_version=<series>"
  echo "============================================================"
  while IFS= read -r v; do
    [[ -z "${v}" ]] && continue
    printf "  %-3s  MES %s\n" "${i}" "${v}"
    i=$((i + 1))
  done <<<"${OLD_VERSIONS}"
  echo
  echo "  q   Back to groups"
  echo "============================================================"
  _print_menu_hint
}

old_version_by_index() {
  local want="$1" i=1 v
  while IFS= read -r v; do
    [[ -z "${v}" ]] && continue
    if [[ "${i}" == "${want}" ]]; then
      printf '%s\n' "${v}"
      return 0
    fi
    i=$((i + 1))
  done <<<"${OLD_VERSIONS}"
  return 1
}

print_old_labs_menu() {
  local mes="$1" line id pb title vms starts helper gname last_g=""
  clear_screen
  echo "============================================================"
  echo " ${OLD_TITLE} - MES ${mes}"
  _print_menu_credit
  echo " Curated scenarios (async / MaxScale / Galera / ops)"
  echo "============================================================"
  while IFS= read -r line; do
    IFS='|' read -r id pb title vms starts helper gname <<<"${line}"
    is_old_scenario_id "${id}" || continue
    if [[ "${gname}" != "${last_g}" ]]; then
      echo
      echo "--- ${gname} ---"
      last_g="${gname}"
    fi
    printf "  %-7s  %-36s  VMs %-5s  %s\n" "${id}" "${pb}" "${vms}" "${title}"
  done <<<"${MENU_TSV}"
  echo
  echo "  q       Back to MES version list"
  echo "============================================================"
  _print_menu_hint
}

print_labs_for_group() {
  local gwant="$1" line id pb title vms starts helper gname
  clear_screen
  echo "============================================================"
  echo " ansible_mariadb - ${gwant}"
  _print_menu_credit
  echo "============================================================"
  while IFS= read -r line; do
    IFS='|' read -r id pb title vms starts helper gname <<<"${line}"
    [[ "${gname}" == "${gwant}" ]] || continue
    printf "  %-7s  %-36s  VMs %-5s  %s\n" "${id}" "${pb}" "${vms}" "${title}"
  done <<<"${MENU_TSV}"
  echo
  echo "  q       Back to groups"
  echo "============================================================"
  _print_menu_hint
}

print_menu() {
  local line id pb title vms starts helper gname last_g=""
  echo
  echo "============================================================"
  echo " ansible_mariadb  (control=${LAB_CONTROL_DETECTED})"
  _print_menu_credit
  echo " Catalog: vars/lab_menu.yml"
  echo "============================================================"
  while IFS= read -r line; do
    IFS='|' read -r id pb title vms starts helper gname <<<"${line}"
    if [[ "${gname}" != "${last_g}" ]]; then
      echo
      echo "--- ${gname} ---"
      last_g="${gname}"
    fi
    printf "  %-7s  %-36s  VMs %-5s  %s\n" "${id}" "${pb}" "${vms}" "${title}"
  done <<<"${MENU_TSV}"
  echo
  echo "  q       Quit"
  echo "============================================================"
}

validate_catalog() {
  local line id pb title vms starts helper gname path missing=0
  echo "Validating catalog against ${PLAYBOOK_DIR}/ ..."
  while IFS= read -r line; do
    IFS='|' read -r id pb title vms starts helper gname <<<"${line}"
    path="${PLAYBOOK_DIR}/${pb}"
    if [[ -f "${path}" ]]; then
      ok "${id} → ${pb}"
    else
      echo "MISSING: ${id} → ${path}" >&2
      missing=$((missing + 1))
    fi
  done <<<"${MENU_TSV}"
  if [[ "${missing}" -gt 0 ]]; then
    die "catalog has ${missing} missing playbook file(s)"
  fi
  ok "all catalog playbooks exist"
}

preflight() {
  local inv="${ANSIBLE_INVENTORY:-}"
  [[ -n "${inv}" ]] || die "ANSIBLE_INVENTORY is empty (source lib/control_node.env.sh failed?)"
  echo "Preflight:"
  echo "  ${LAB_MENU_CREDIT}"
  echo "  ansible-playbook: $(command -v ansible-playbook)"
  echo "  inventory:        ${inv}"
  echo "  control node:     ${LAB_CONTROL_DETECTED}"
  if [[ -z "${MARIADB_ENTERPRISE_TOKEN:-}" ]]; then
    warn "MARIADB_ENTERPRISE_TOKEN not set in env (group_vars may still provide a default token)"
  else
    ok "MARIADB_ENTERPRISE_TOKEN is set"
  fi
}

# Parse ansible PLAY RECAP from a log: any failed>0 or unreachable>0 ⇒ fail
validate_recap() {
  local log="$1"
  "${MENU_PYTHON}" - "${log}" <<'PY'
import re, sys
path = sys.argv[1]
try:
    text = open(path, encoding="utf-8", errors="replace").read()
except OSError as e:
    print(f"ERROR: cannot read log: {e}", file=sys.stderr)
    sys.exit(2)

# Prefer last PLAY RECAP block
idx = text.rfind("PLAY RECAP")
if idx < 0:
    # Some failures abort before recap
    if re.search(r"ERROR!|fatal:|FAILED!", text):
        print("VALIDATION: no PLAY RECAP; log contains ERROR/fatal/FAILED")
        sys.exit(1)
    print("VALIDATION: no PLAY RECAP found in log")
    sys.exit(1)

block = text[idx:]
# host lines look like: hostname : ok=1  changed=0  unreachable=0  failed=0  ...
pat = re.compile(
    r"^\S+\s*:\s*.*?unreachable=(?P<u>\d+)\s+failed=(?P<f>\d+)",
    re.MULTILINE | re.IGNORECASE,
)
rows = list(pat.finditer(block))
if not rows:
    print("VALIDATION: PLAY RECAP present but no host summary lines parsed")
    sys.exit(1)

failed = unreachable = 0
for m in rows:
    failed += int(m.group("f"))
    unreachable += int(m.group("u"))

print(f"VALIDATION: PLAY RECAP hosts={len(rows)} failed={failed} unreachable={unreachable}")
if failed or unreachable:
    sys.exit(1)
sys.exit(0)
PY
}

run_selected() {
  local row="$1"
  local id pb title vms starts helper gname path stamp log latest cmd_args=()

  IFS='|' read -r id pb title vms starts helper gname <<<"${row}"
  path="${PLAYBOOK_DIR}/${pb}"
  [[ -f "${path}" ]] || die "playbook not found: ${path}"

  cmd_args=(ansible-playbook "playbooks/${pb}")
  if [[ -n "${MES_VERSION}" ]]; then
    cmd_args+=(-e "mariadb_server_version=${MES_VERSION}")
  fi
  if [[ "$(printf '%s' "${id}" | tr '[:lower:]' '[:upper:]')" == "REMOVE" && "${DESTROY}" -eq 1 ]]; then
    cmd_args+=(-e "remove_vms_destroy=true")
  fi
  if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
    cmd_args+=("${EXTRA_ARGS[@]}")
  fi

  echo
  echo "Selected:"
  echo "  id:        ${id}"
  echo "  playbook:  playbooks/${pb}"
  echo "  title:     ${title}"
  echo "  vms:       ${vms}"
  echo "  starts:    ${starts}"
  if [[ -n "${MES_VERSION}" ]]; then
    echo "  MES pin:   mariadb_server_version=${MES_VERSION}"
  else
    echo "  MES pin:   (default from group_vars / env)"
  fi
  echo "  command:   ${cmd_args[*]}"
  echo

  if [[ "${YES}" -ne 1 ]]; then
    local ans
    read -r -p "Run this playbook now? [y/N] " ans
    case "${ans}" in
      y|Y|yes|YES) ;;
      *) echo "Aborted."; exit 0 ;;
    esac
  fi

  preflight
  mkdir -p "${LOG_DIR}"
  stamp="$(date +%Y%m%d-%H%M%S)"
  if [[ -n "${MES_VERSION}" ]]; then
    log="${LOG_DIR}/ansible-menu-${id}-mes${MES_VERSION}-${stamp}.log"
  else
    log="${LOG_DIR}/ansible-menu-${id}-${stamp}.log"
  fi
  latest="${LOG_DIR}/ansible-menu-latest.log"
  export ANSIBLE_LOG_PATH="${log}"

  echo "========================================" | tee "${log}"
  echo "${LAB_MENU_CREDIT}" | tee -a "${log}"
  echo "START $(date -Iseconds)" | tee -a "${log}"
  echo "ID=${id} PLAYBOOK=playbooks/${pb}" | tee -a "${log}"
  echo "MES_VERSION=${MES_VERSION:-default}" | tee -a "${log}"
  echo "CONTROL=${LAB_CONTROL_DETECTED} INVENTORY=${ANSIBLE_INVENTORY}" | tee -a "${log}"
  echo "CMD: ${cmd_args[*]}" | tee -a "${log}"
  echo "========================================" | tee -a "${log}"

  local rc=0
  set +e
  "${cmd_args[@]}" 2>&1 | tee -a "${log}"
  rc=${PIPESTATUS[0]}
  set -e

  echo "========================================" | tee -a "${log}"
  echo "END $(date -Iseconds) ansible_rc=${rc}" | tee -a "${log}"
  ln -sfn "$(basename "${log}")" "${latest}"

  local recap_rc=0
  set +e
  validate_recap "${log}"
  recap_rc=$?
  set -e

  echo
  if [[ "${rc}" -ne 0 ]]; then
    echo
    echo "RESULT: FAILED (ansible-playbook exit ${rc})"
    exit "${rc}"
  fi
  if [[ "${recap_rc}" -ne 0 ]]; then
    echo
    echo "RESULT: FAILED (PLAY RECAP validation: failed/unreachable hosts or incomplete run)"
    exit 1
  fi

  echo
  echo "RESULT: SUCCESS (exit 0 and PLAY RECAP clean)"
  exit 0
}

# Interactive: version → curated scenario (sets MES_VERSION)
interactive_old_enterprise() {
  [[ -n "${OLD_VERSIONS}" ]] || die "old_enterprise.versions missing in ${MENU_YAML}"
  [[ -n "${OLD_SCENARIO_IDS}" ]] || die "old_enterprise.scenario_ids missing in ${MENU_YAML}"

  while true; do
    print_old_version_menu
    local ver_choice="" mes=""
    read -r -p "Choose MES version number (or q): " ver_choice
    ver_choice="$(printf '%s' "${ver_choice}" | tr -d '[:space:]')"
    case "${ver_choice}" in
      "") continue ;;
      q|Q|quit|QUIT|exit|EXIT) return 0 ;;
    esac
    if ! [[ "${ver_choice}" =~ ^[0-9]+$ ]]; then
      MENU_HINT="invalid version choice: ${ver_choice}"
      continue
    fi
    if ! mes="$(old_version_by_index "${ver_choice}")"; then
      MENU_HINT="invalid version choice: ${ver_choice}"
      continue
    fi
    MES_VERSION="${mes}"

    while true; do
      print_old_labs_menu "${MES_VERSION}"
      local local_choice="" row="" id_up=""
      read -r -p "Choose scenario id (or q to change MES version): " local_choice
      local_choice="$(printf '%s' "${local_choice}" | tr -d '[:space:]')"
      case "${local_choice}" in
        "") continue ;;
        q|Q|quit|QUIT|exit|EXIT)
          MES_VERSION=""
          break
          ;;
      esac
      if ! is_old_scenario_id "${local_choice}"; then
        MENU_HINT="not in OLD curated list: ${local_choice}"
        continue
      fi
      if ! row="$(lookup_row "${local_choice}")"; then
        MENU_HINT="unknown choice: ${local_choice}"
        continue
      fi
      id_up="$(printf '%s' "${local_choice}" | tr '[:lower:]' '[:upper:]')"
      if [[ "${id_up}" == "REMOVE" && "${DESTROY}" -eq 0 ]]; then
        local d_ans=""
        read -r -p "Also DESTROY VM disks (remove_vms_destroy=true)? [y/N] " d_ans
        case "${d_ans}" in
          y|Y|yes|YES) DESTROY=1 ;;
        esac
      fi
      run_selected "${row}"
    done
  done
}

if [[ "${LIST_ONLY}" -eq 1 ]]; then
  print_menu
  echo
  echo "--- ${OLD_TITLE} (option o) ---"
  echo "  versions: $(echo "${OLD_VERSIONS}" | tr '\n' ' ')"
  echo "  scenarios: $(echo "${OLD_SCENARIO_IDS}" | tr '\n' ' ')"
  exit 0
fi

if [[ "${CHECK_ONLY}" -eq 1 ]]; then
  validate_catalog
  # also check curated old ids resolve
  _sid=""
  while IFS= read -r _sid; do
    [[ -z "${_sid}" ]] && continue
    lookup_row "${_sid}" >/dev/null || die "old_enterprise scenario_ids unknown id: ${_sid}"
  done <<<"${OLD_SCENARIO_IDS}"
  ok "old_enterprise scenario_ids all resolve"
  exit 0
fi

if [[ -n "${CHOICE}" ]]; then
  if [[ -n "${MES_VERSION}" ]] && ! is_old_version "${MES_VERSION}"; then
    warn "MES ${MES_VERSION} is not in old_enterprise.versions list; passing anyway"
  fi
  if [[ -n "${MES_VERSION}" ]] && ! is_old_scenario_id "${CHOICE}"; then
    warn "choice ${CHOICE} is outside curated OLD list; still running with --mes ${MES_VERSION}"
  fi
  row="$(lookup_row "${CHOICE}")" || die "unknown choice '${CHOICE}' (use --list)"
  run_selected "${row}"
fi

# Interactive loop: groups → labs (q on labs returns to groups; q on groups exits)
# Special: o = MariaDB ENT OLD Versions
while true; do
  print_group_menu
  group_choice=""
  read -r -p "Choose group, o (OLD MES), or q: " group_choice
  group_choice="$(printf '%s' "${group_choice}" | tr -d '[:space:]')"
  case "${group_choice}" in
    "") continue ;;
    q|Q|quit|QUIT|exit|EXIT) echo "Bye."; exit 0 ;;
    o|O)
      interactive_old_enterprise
      continue
      ;;
  esac
  if ! [[ "${group_choice}" =~ ^[0-9]+$ ]]; then
    MENU_HINT="invalid group: ${group_choice}"
    continue
  fi
  if ! group_name="$(group_name_by_index "${group_choice}")"; then
    MENU_HINT="invalid group: ${group_choice}"
    continue
  fi

  # Normal path: clear any leftover MES pin from OLD submenu
  MES_VERSION=""

  while true; do
    print_labs_for_group "${group_name}"
    local_choice=""
    read -r -p "Choose scenario id (or q to go back): " local_choice
    local_choice="$(printf '%s' "${local_choice}" | tr -d '[:space:]')"
    case "${local_choice}" in
      "") continue ;;
      q|Q|quit|QUIT|exit|EXIT) break ;;  # back to groups
    esac
    if ! row="$(lookup_row_in_group "${local_choice}" "${group_name}")"; then
      MENU_HINT="invalid choice for this group: ${local_choice}"
      continue
    fi
    id_up="$(printf '%s' "${local_choice}" | tr '[:lower:]' '[:upper:]')"
    if [[ "${id_up}" == "REMOVE" && "${DESTROY}" -eq 0 ]]; then
      d_ans=""
      read -r -p "Also DESTROY VM disks (remove_vms_destroy=true)? [y/N] " d_ans
      case "${d_ans}" in
        y|Y|yes|YES) DESTROY=1 ;;
      esac
    fi
    run_selected "${row}"
  done
done
