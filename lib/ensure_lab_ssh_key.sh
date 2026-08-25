# Created by Luis Contreras
# shellcheck shell=bash
# Ensure a lab SSH keypair exists on the control node (Mac / Linux / Proxmox).
# Idempotent: creates once under ansible_mariadb/.ssh/, never overwrites an existing key.
#
# Usage (usually sourced from lib/control_node.env.sh):
#   source lib/ensure_lab_ssh_key.sh
#
# Override paths:
#   export LAB_SSH_PRIVATE_KEY=/path/to/key
#   export LAB_SSH_PUBLIC_KEY=/path/to/key.pub

_lab_ensure_ssh_key() {
  local root priv pub dir
  if [[ -n "${_lab_ansible_root:-}" ]]; then
    root="${_lab_ansible_root}"
  elif [[ -f "./lib/control_node.env.sh" ]]; then
    root="$(pwd -P)"
  else
    root="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd -P)"
  fi

  export LAB_SSH_DIR="${LAB_SSH_DIR:-${root}/.ssh}"
  export LAB_SSH_PRIVATE_KEY="${LAB_SSH_PRIVATE_KEY:-${LAB_SSH_DIR}/id_ed25519_lab}"
  export LAB_SSH_PUBLIC_KEY="${LAB_SSH_PUBLIC_KEY:-${LAB_SSH_PRIVATE_KEY}.pub}"

  priv="${LAB_SSH_PRIVATE_KEY}"
  pub="${LAB_SSH_PUBLIC_KEY}"
  dir="$(dirname "${priv}")"

  mkdir -p "${dir}"
  chmod 700 "${dir}" 2>/dev/null || true

  if [[ -f "${priv}" && -f "${pub}" ]]; then
    chmod 600 "${priv}" 2>/dev/null || true
    chmod 644 "${pub}" 2>/dev/null || true
    return 0
  fi

  if [[ -f "${priv}" && ! -f "${pub}" ]]; then
    echo "ERROR: private key exists without .pub: ${priv}" >&2
    return 1
  fi

  if ! command -v ssh-keygen >/dev/null 2>&1; then
    echo "ERROR: ssh-keygen not found (needed to create lab SSH key)" >&2
    return 1
  fi

  echo "Creating lab SSH keypair: ${priv}"
  # Empty passphrase: lab automation (Ansible) must be non-interactive
  ssh-keygen -t ed25519 -f "${priv}" -N "" -C "mariadb-lab@$(hostname -s 2>/dev/null || hostname)" </dev/null
  chmod 600 "${priv}"
  chmod 644 "${pub}"
  echo "Public key: ${pub}"
}

_lab_ensure_ssh_key
