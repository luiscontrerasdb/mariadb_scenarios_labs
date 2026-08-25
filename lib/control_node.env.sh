# Created by Luis Contreras
# shellcheck shell=bash
# Shared control-node detection for Mac / Linux laptop / Proxmox host.
# Compatible with bash AND zsh (macOS default shell is often zsh).
#
# Usage (from ansible_mariadb/ directory, before ansible-playbook):
#   source lib/control_node.env.sh
#
# Override auto-detect:
#   export LAB_CONTROL_NODE=remote    # force SSH to Proxmox
#   export LAB_CONTROL_NODE=proxmox   # force local connection on hypervisor
#   export LAB_CONTROL_NODE=auto      # default

# Resolve ansible/ root (works when sourced from bash or zsh)
_lab_resolve_ansible_root() {
  # 1) Prefer cwd when already in ansible/
  if [[ -f "./inventory/lab_nodes.yml" && -f "./lib/control_node.env.sh" ]]; then
    pwd -P
    return 0
  fi
  # 2) Resolve from this file's path
  local self dir
  if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    self="${BASH_SOURCE[0]}"
  elif [[ -n "${ZSH_VERSION:-}" ]]; then
    # zsh: path of the file being sourced
    self="${(%):-%x}"
  else
    self="$0"
  fi
  dir="$(cd "$(dirname "${self}")" && pwd -P)"
  (cd "${dir}/.." && pwd -P)
}

_lab_ansible_root="$(_lab_resolve_ansible_root)"

if [[ ! -f "${_lab_ansible_root}/inventory/lab_nodes.yml" ]]; then
  echo "ERROR: expected ${_lab_ansible_root}/inventory/lab_nodes.yml" >&2
  echo "       cd into the ansible_mariadb/ directory, then: source ./lib/control_node.env.sh" >&2
  return 1 2>/dev/null || exit 1
fi

# --- detect where we are ---
_lab_mode="${LAB_CONTROL_NODE:-auto}"
_lab_detected="remote"

if [[ "${_lab_mode}" == "proxmox" ]]; then
  _lab_detected="proxmox"
elif [[ "${_lab_mode}" == "remote" ]]; then
  _lab_detected="remote"
elif [[ -d /etc/pve ]] && command -v qm >/dev/null 2>&1; then
  _lab_detected="proxmox"
else
  _lab_detected="remote"
fi

case "${_lab_detected}" in
  proxmox)
    export ANSIBLE_INVENTORY="${_lab_ansible_root}/inventory/lab_nodes.yml,${_lab_ansible_root}/inventory/proxmox_local.yml"
    ;;
  *)
    export ANSIBLE_INVENTORY="${_lab_ansible_root}/inventory/lab_nodes.yml,${_lab_ansible_root}/inventory/proxmox_remote.yml"
    ;;
esac

export LAB_CONTROL_DETECTED="${_lab_detected}"
export ANSIBLE_HOST_KEY_CHECKING="${ANSIBLE_HOST_KEY_CHECKING:-False}"

# --- light preflight (warnings only unless LAB_STRICT=1) ---
_lab_warn() { echo "WARNING: $*" >&2; }
_lab_fail() { echo "ERROR: $*" >&2; return 1; }

if ! command -v ansible-playbook >/dev/null 2>&1; then
  if [[ "${LAB_STRICT:-0}" == "1" ]]; then
    _lab_fail "ansible-playbook not found. Install Ansible first (see README)."
  else
    _lab_warn "ansible-playbook not found in PATH."
  fi
fi

# Password auth remains the fallback (first bootstrap, or if key not deployed yet)
if ! command -v sshpass >/dev/null 2>&1; then
  _msg="sshpass not found - needed for guest password SSH fallback (root/laboratorio)."
  case "$(uname -s)" in
    Darwin) _msg+=" Install: brew install hudochenkov/sshpass/sshpass" ;;
    Linux)  _msg+=" Install: apt install sshpass   (or dnf install sshpass)" ;;
  esac
  if [[ "${LAB_STRICT:-0}" == "1" ]]; then
    _lab_fail "${_msg}"
  else
    _lab_warn "${_msg}"
  fi
fi

if [[ "${_lab_detected}" == "proxmox" ]] && [[ ! -d /etc/pve ]]; then
  _lab_warn "LAB_CONTROL_NODE=proxmox but /etc/pve not found - qm tasks will fail unless you are on the hypervisor."
fi

# Lab SSH key (ed25519 under ansible_mariadb/.ssh/) - guests keep password as fallback
# shellcheck source=ensure_lab_ssh_key.sh
if [[ -f "${_lab_ansible_root}/lib/ensure_lab_ssh_key.sh" ]]; then
  # shellcheck disable=SC1091
  source "${_lab_ansible_root}/lib/ensure_lab_ssh_key.sh" || _lab_warn "could not ensure lab SSH key"
fi

# Banner is optional (run_lab_menu.sh sets LAB_CONTROL_QUIET=1)
if [[ "${LAB_CONTROL_QUIET:-0}" != "1" ]]; then
  echo "Control node : ${_lab_detected}  (override with LAB_CONTROL_NODE=remote|proxmox|auto)"
  echo "Ansible root : ${_lab_ansible_root}"
  echo "Inventory    : ${ANSIBLE_INVENTORY}"
  if [[ -n "${LAB_SSH_PRIVATE_KEY:-}" && -f "${LAB_SSH_PRIVATE_KEY:-}" ]]; then
    echo "Lab SSH key  : ${LAB_SSH_PRIVATE_KEY}  (password fallback still enabled)"
  fi
fi
