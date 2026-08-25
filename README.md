# Ansible MariaDB Scenarios

**Created by:** Luis Contreras  
**Version:** 0.1.0

Ansible lab that clones Proxmox VMs, installs **MariaDB Enterprise Server**, and builds one HA / replication / MaxScale / support scenario at a time.

You only need **one script**: `./mariadb-lab.sh`.

**Author:** Luis Contreras — Associate Support Engineer  
**Email:** [lcontreras@mariadb.com](mailto:lcontreras@mariadb.com)  
**Organization:** MariaDB plc — [www.mariadb.com](https://www.mariadb.com)

Comments and improvements are welcome. I hope this lab is useful.

| You get | Purpose |
|---------|---------|
| [`README.md`](README.md) | How to configure and run the lab |
| [`docs/SCENARIO_MATRIX.md`](docs/SCENARIO_MATRIX.md) | Symptom / ticket → menu id |
| [`docs/README.md`](docs/README.md) | Documentation index |
| [`mariadb-lab.sh`](mariadb-lab.sh) | The only command you run |
| [`ansible_mariadb.code-workspace`](ansible_mariadb.code-workspace) | VS Code / Cursor workspace (open this folder) |
| [`ansible.cfg`](ansible.cfg) + [`requirements.yml`](requirements.yml) | Ansible defaults and collections |
| [`group_vars/all.yml`](group_vars/all.yml) | Token, Proxmox, passwords, versions |
| [`vars/`](vars/) | Clone map, menu catalog, OS packages |
| [`inventory/`](inventory/) | Guest IPs/VMIDs + Proxmox connection |
| [`lib/`](lib/) | Control-node detect + SSH key create |
| [`playbooks/`](playbooks/) | All scenarios (`site-*.yml` + steps) |
| [`tasks/`](tasks/) + [`templates/`](templates/) | Install, OS detect, CNF/network templates |
| [`logs/`](logs/) | Created when you run a lab |
| [`.ssh/`](.ssh/) | Lab SSH key is **created on first run** on each machine |

Edit the four files in [section 4](#4-what-you-must-change) and paste your customer key ([section 5](#5-mariadb-enterprise-customer-key-required-for-installs)) before the first run.

---

## Disclaimer (read this first)

This is an **early shareable version** of the lab (v0.1.0). It is meant for colleagues to try the same scenarios on their own Proxmox.

- **Some options may not work correctly** in every environment (OS, MariaDB version, MaxScale version, Proxmox setup, or network).
- Upgrade labs, older Enterprise series (`--mes 10.2` … `10.6`), and some MaxScale / recovery drills are the most likely to need extra care.
- Failures are expected in this version. **Fixes and improvements will come in later releases.**
- This is a **lab**, not a production installer. Use it on a dedicated Proxmox lab, not on customer production hosts.

If a scenario fails, tear the VMs down with `REMOVE --destroy` and try another option, or send the log under `logs/` together with what you tried.

Comments, fixes, and ideas for improvement are welcome — please write to [lcontreras@mariadb.com](mailto:lcontreras@mariadb.com).

---

## Table of contents

0. [Mandatory checklist (before first run)](#0-mandatory-checklist-before-first-run)
1. [What this lab does](#1-what-this-lab-does)
2. [What you need](#2-what-you-need)
3. [Prepare the base VM (required for CREATE)](#3-prepare-the-base-vm-required-for-create) ← do this first
4. [What you must change](#4-what-you-must-change)
5. [MariaDB Enterprise customer key (required for installs)](#5-mariadb-enterprise-customer-key-required-for-installs)
6. [Install (one-time)](#6-install-one-time)
7. [How to use](#7-how-to-use)
8. [Available options](#8-available-options) — ticket map: [docs/SCENARIO_MATRIX.md](docs/SCENARIO_MATRIX.md); [family diagrams](#family-diagrams-default-ips)
9. [Typical workflow](#9-typical-workflow)
10. [SSH key (passwordless login)](#10-ssh-key-passwordless-login)
11. [If something fails](#11-if-something-fails)
12. [Scripts and playbooks (internal map)](#12-scripts-and-playbooks-internal-map)

---

## 0. Mandatory checklist (before first run)

Do **all** of this before `./mariadb-lab.sh`. Details are in the sections linked below.

### On Proxmox

- [ ] You have a **Proxmox VE** host and can run `qm clone`.
- [ ] You have a **base VM / template** on a [supported OS](#2-what-you-need) (Debian 11/12/13, Ubuntu 22.04/24.04/26.04, RHEL 8/9/10, or AlmaLinux 8/9/10).
- [ ] Inside that base VM you installed **`qemu-guest-agent`**, **`openssh-server`**, **`python3`**, and **`iproute2`/`iproute`**, and the agent + SSH are **enabled and running**. [Section 3](#3-prepare-the-base-vm-required-for-create)
- [ ] In Proxmox, **QEMU Guest Agent** is enabled on that VM (`Options` → Enabled).
- [ ] SSH allows password login for the account you will use (`PermitRootLogin yes`, `PasswordAuthentication yes`). You know that password.
- [ ] **No Cloud-Init disk** on the template. **Do not** install MariaDB/MaxScale on the template.
- [ ] The template NIC is on the **same bridge/VLAN** as the gateway you will put in `group_vars`.
- [ ] Four **free VMIDs** and four **free static IPs** (defaults in the files are examples only: 201–204 / `192.168.8.151`–`.154`).
- [ ] Enough disk on Proxmox for **four full clones**.

### Customer key (installs will fail without this)

- [ ] You have a MariaDB **Customer Download Token** from [id.mariadb.com](https://id.mariadb.com).
- [ ] You pasted it into [`group_vars/all.yml`](group_vars/all.yml) as `mariadb_enterprise_token` (replace `YOUR_MARIADB_ENTERPRISE_TOKEN`). [Section 5](#5-mariadb-enterprise-customer-key-required-for-installs)

### Files you must edit (your lab, not the examples)

- [ ] [`group_vars/all.yml`](group_vars/all.yml) — Proxmox IP/password, template VMID, guest password, gateway/DNS, token, MariaDB version.
- [ ] [`vars/galera_vms.yml`](vars/galera_vms.yml) — hostname, VMID, IP per lab VM.
- [ ] [`inventory/lab_nodes.yml`](inventory/lab_nodes.yml) — **same** hostname/VMID/IP + `galera_cluster_peers` + `ansible_password`.
- [ ] [`inventory/proxmox_remote.yml`](inventory/proxmox_remote.yml) — same Proxmox IP/user/password (skip this file if you run Ansible **on** Proxmox).

[Section 4](#4-what-you-must-change) has copy-paste examples.

### On the machine where you run Ansible (Mac, Linux laptop, or the Proxmox host)

- [ ] **python3** is installed (the menu reads YAML with it).
- [ ] **Ansible** is installed (`ansible-playbook` in `PATH`).
- [ ] **sshpass** is installed (first SSH to guests still uses the password).
- [ ] Collections: `ansible-galaxy collection install -r requirements.yml`
- [ ] From a **laptop**, you can SSH to Proxmox as the user in `proxmox_remote.yml`. After CREATE, that same machine must **reach the guest IPs** (same LAN or routed).
- [ ] From **Proxmox itself**, run as **root** so `qm` works.

Install commands: [section 6](#6-install-one-time).

### Rules that will break the lab if ignored

- [ ] Run **only one scenario at a time**. Before switching: `./mariadb-lab.sh -c REMOVE --destroy -y`
- [ ] The first SSH to clones uses the **guest password**. After CREATE/SSHKEYS, the lab SSH key is copied to every node ([section 10](#10-ssh-key-passwordless-login)).

When the boxes above are done:

```bash
cd /path/to/ansible_mariadb
./mariadb-lab.sh              # menu
# or:
./mariadb-lab.sh -c CREATE -y
./mariadb-lab.sh -c A -y      # example: Galera
```

---

## 1. What this lab does

1. Clones a Proxmox **template** (golden OS image) into lab VMs (`node1` … `node4`).
2. Sets a **static IP** on each clone.
3. Writes **all lab hostnames** (`node1`–`node4`) into `/etc/hosts` on every guest (from `vars/galera_vms.yml`).
4. Deploys an SSH key (password stays as fallback).
5. Installs MariaDB Enterprise (and MaxScale when the scenario needs it).
6. Configures **one** topology (Galera, async replication, MaxScale, backup/PITR, …).

**Run only one scenario at a time.** Switching without `REMOVE --destroy` can mix Galera / MaxScale / GTID state.

---

## 2. What you need

| Item | Notes |
|------|--------|
| **Proxmox VE** | A template VM you can clone (`qm clone`) |
| **Base / template OS** | Debian 11/12/13, Ubuntu 22.04/24.04/26.04, RHEL 8/9/10, or AlmaLinux 8/9/10 |
| **Packages inside the base VM** | **Required.** Without them, `CREATE` cannot set IPs on Proxmox. See [section 3](#3-prepare-the-base-vm-required-for-create) |
| **MariaDB Enterprise customer key** | **Required for every MariaDB/MaxScale install.** Put it in [`group_vars/all.yml`](group_vars/all.yml). See [section 5](#5-mariadb-enterprise-customer-key-required-for-installs) |
| **Control node** | Your Mac, a Linux laptop, **or** the Proxmox host itself |
| **Ansible + sshpass** | See [Install](#6-install-one-time) |

The template is **not** a lab node. By default the template is VMID `100`. Lab nodes are `201`–`204`.

---

## 3. Prepare the base VM (required for CREATE)

**This step is mandatory.** `CREATE` (and every topology that clones VMs) does **not** use Cloud-Init. After `qm clone`, Proxmox talks to the guest with **QEMU Guest Agent** to set hostname and static IP, then Ansible logs in over **SSH**.

If the base VM is missing the packages below, clone may finish but the playbook will hang or fail on:

- `Wait for qemu-guest-agent` (`AGENT_TIMEOUT`)
- `Force static IP via guest-agent`
- `Wait for SSH` (`SSH_TIMEOUT`)

Do **not** install MariaDB (or MaxScale) on the base VM. The lab installs those on the clones.

### Packages that must already be installed

Install these **inside the guest** (the VM you will clone), then enable the services, then convert it to a Proxmox template.

| Package | Why CREATE needs it |
|---------|---------------------|
| **`qemu-guest-agent`** | Proxmox `qm agent ping` / `qm guest exec` set hostname and IP. **This is the most important package.** |
| **`openssh-server`** | Ansible connects as `root` (or `guest_user`) after the IP is applied |
| **`python3`** | Ansible modules on the guest |
| **`iproute2`** (Debian/Ubuntu) or **`iproute`** (RHEL/Alma) | The guest-agent script uses `ip addr` / `ip link` / `ip route` |
| **`bash`** | Already on supported distros; `qm guest exec` runs a bash script |

Also enable **QEMU Guest Agent** on the VM in Proxmox (`Options` → `QEMU Guest Agent` → Enabled). The playbook sets `--agent enabled=1` on clones, but the **daemon must be installed and running in the guest image**.

### Debian / Ubuntu (inside the base VM)

```bash
apt update
apt install -y qemu-guest-agent openssh-server python3 iproute2
systemctl enable --now qemu-guest-agent
systemctl enable --now ssh
```

On some Debian images the SSH unit is `ssh`; if that fails, use `systemctl enable --now sshd`.

Allow password login for the account you will put in `guest_user` / `guest_password` (usually `root`):

```bash
# /etc/ssh/sshd_config (or a drop-in under sshd_config.d/)
PermitRootLogin yes
PasswordAuthentication yes
```

Then `systemctl restart ssh` (or `sshd`). Set the password you will copy into `group_vars/all.yml`:

```bash
passwd root
```

### RHEL / AlmaLinux (inside the base VM)

```bash
dnf install -y qemu-guest-agent openssh-server python3 iproute
systemctl enable --now qemu-guest-agent
systemctl enable --now sshd
```

Same SSH rules: `PermitRootLogin yes`, `PasswordAuthentication yes`, and a known root password.

### Proxmox checks before you convert the VM to a template

1. Guest agent answers:

```bash
qm agent <TEMPLATE_VMID> ping
```

2. SSH works from the control node to the **current** template IP (whatever DHCP/static address it has while you build it).
3. The NIC is on the **same bridge/VLAN** as `galera_gateway` (clones inherit that NIC).
4. **Do not** attach a Cloud-Init disk. It is not used and can make `qm start` fail on some storage.
5. Optional but usual: stop the VM and convert it:

```bash
qm shutdown <TEMPLATE_VMID>
qm template <TEMPLATE_VMID>
```

`qm clone` also works from a stopped VM that is not a template. Put that VMID in `proxmox_template_vmid`.

### Quick verify after CREATE

If guest-agent and SSH were installed correctly, `CREATE` should reach `SSH_OK` for `node1`–`node4`. If it times out on the agent, go back to this section — the base image is the problem, not the Ansible variables.

---

## 4. What you must change

The numbers below (`192.168.8.x`, VMIDs `201`–`204`, template `100`, password `laboratorio`) are **examples from one lab**. They will not work on your Proxmox until you replace them.

You edit **four files**. Hostnames, VMIDs, and IPs must stay **the same in both clone map and inventory**.

| What | File | Variables |
|------|------|-----------|
| Proxmox IP, user, password, template VMID, guest password, network, MES token, MariaDB version | [`group_vars/all.yml`](group_vars/all.yml) | see table A |
| Hostname, VMID, IP of each lab VM (used by clone / create / remove) | [`vars/galera_vms.yml`](vars/galera_vms.yml) | `name`, `vmid`, `ip` |
| Same hostname, VMID, IP + Ansible groups | [`inventory/lab_nodes.yml`](inventory/lab_nodes.yml) | `ansible_host`, `galera_vmid`, `galera_cluster_peers`, `ansible_password` |
| Proxmox SSH (when you run from a laptop) | [`inventory/proxmox_remote.yml`](inventory/proxmox_remote.yml) | `ansible_host`, `ansible_user`, `ansible_password` |

If you still use [`inventory/lab.yml`](inventory/lab.yml), keep it in sync too. `./mariadb-lab.sh` does **not** need that file.

### A. `group_vars/all.yml` (shared settings)

```yaml
# Proxmox hypervisor (laptop → SSH to Proxmox)
proxmox_ssh_host: 192.168.8.200          # YOUR Proxmox IP
proxmox_ssh_user: root
proxmox_ssh_password: laboratorio        # YOUR Proxmox SSH password

# Golden image to clone (not a lab node)
proxmox_template_vmid: 100               # YOUR template VMID

# Must match the template guest account
guest_user: root
guest_password: laboratorio              # YOUR template password

# Lab LAN for the clones
galera_netmask_cidr: 24
galera_gateway: 192.168.8.1              # YOUR gateway
galera_nameservers:
  - 192.168.8.1

# Required: your MariaDB Enterprise customer download key (see README section 5)
# Paste it in group_vars/all.yml as mariadb_enterprise_token
mariadb_enterprise_token: "YOUR_MARIADB_ENTERPRISE_TOKEN"

mariadb_server_version: "11.4"           # or 10.6, 11.8, …
mariadb_root_password: "RootLab2026!"    # MariaDB root password set by the lab
```

**Do not skip the customer key.** Without a valid token, `mariadb_es_repo_setup` cannot add the Enterprise repo and the install fails. Full steps: [section 5](#5-mariadb-enterprise-customer-key-required-for-installs).

### B. `vars/galera_vms.yml` (clone map)

```yaml
galera_vms:
  - name: node1
    vmid: 201              # free Proxmox VMID
    ip: 192.168.8.151      # free static IP on your LAN
    bootstrap: true
  - name: node2
    vmid: 202
    ip: 192.168.8.152
    bootstrap: false
  - name: node3
    vmid: 203
    ip: 192.168.8.153
    bootstrap: false
  - name: node4
    vmid: 204
    ip: 192.168.8.154
    bootstrap: false
```

### C. `inventory/lab_nodes.yml` (Ansible hosts)

Keep **the same** hostname, VMID, and IP as in `galera_vms.yml`:

```yaml
node1:
  ansible_host: 192.168.8.151
  galera_node_ip: 192.168.8.151
  galera_vmid: 201
  galera_bootstrap: true
  mariadb_server_id: 1
# … node2, node3, node4 the same way …

# Galera peers = node1-node3 IPs (node4 is often MaxScale / DR)
galera_cluster_peers: "192.168.8.151,192.168.8.152,192.168.8.153"

ansible_password: laboratorio            # same as guest_password
```

### D. `inventory/proxmox_remote.yml` (laptop → Proxmox)

Must match `proxmox_ssh_*` in `group_vars/all.yml`:

```yaml
pve:
  ansible_host: 192.168.8.200
  ansible_user: root
  ansible_password: laboratorio
```

If you run Ansible **on the Proxmox host**, you do not need to edit this file. The script switches to `inventory/proxmox_local.yml` automatically.

### Example: your lab uses another network

Suppose your Proxmox is `10.0.0.5`, gateway is `10.0.0.1`, template is VMID `150`, and lab VMs should be `301`–`304` with IPs `.11`–`.14`.

| Setting | Example value | Where |
|---------|---------------|--------|
| Proxmox IP | `10.0.0.5` | `group_vars/all.yml` **and** `proxmox_remote.yml` |
| Template VMID | `150` | `group_vars/all.yml` → `proxmox_template_vmid` |
| Gateway / DNS | `10.0.0.1` | `group_vars/all.yml` |
| node1 | VMID `301`, IP `10.0.0.11` | `galera_vms.yml` **and** `lab_nodes.yml` |
| node2 | VMID `302`, IP `10.0.0.12` | same |
| node3 | VMID `303`, IP `10.0.0.13` | same |
| node4 | VMID `304`, IP `10.0.0.14` | same |
| Galera peers | `10.0.0.11,10.0.0.12,10.0.0.13` | `lab_nodes.yml` → `galera_cluster_peers` |

### Optional variables (change later if you need them)

| Variable | File | Default | When to change |
|----------|------|---------|----------------|
| `mariadb_server_version` | `group_vars/all.yml` | `11.4` | Install a different MES series |
| `mariadb_root_password` | same | `RootLab2026!` | Lab MariaDB root password |
| `maxscale_repo` | same | `auto` | Force `enterprise` or `community` |
| `upgrade_mariadb_from_version` / `upgrade_mariadb_to_version` | same | `10.6` → `11.4` | Upgrade labs K / M |
| `upgrade_maxscale_from_version` / `upgrade_maxscale_to_version` | same | `24.02` → `25.01` | Upgrade lab L |
| `delayed_replica_seconds` | same | `60` | Delayed replica lab F |
| `galera_interface` | same | empty (auto) | NIC name was detected wrong |

You can override many of these on the command line:

```bash
export MARIADB_SERVER_VERSION=10.6
export MARIADB_ROOT_PASSWORD='YourPass'
./mariadb-lab.sh -c A -y
```

Or pin an older series for one run:

```bash
./mariadb-lab.sh -c C --mes 10.5 -y
```

---

## 5. MariaDB Enterprise customer key (required for installs)

**Without this key, MariaDB Enterprise Server and MaxScale will not install.**  
`CREATE` can still clone VMs, but any scenario that adds the Enterprise repo (`A`, `C`, `B`, upgrades, …) will fail at `mariadb_es_repo_setup`.

The key is the **Customer Download Token** from MariaDB (sometimes called customer key / enterprise token). Get it here:

1. Sign in at [https://id.mariadb.com](https://id.mariadb.com)
2. Open **Customer Downloads** / download tokens
3. Copy the token (UUID-style string)

### Where to put it

Put it in **one place**:

**File:** [`group_vars/all.yml`](group_vars/all.yml)  
**Variable:** `mariadb_enterprise_token`

Replace the placeholder `YOUR_MARIADB_ENTERPRISE_TOKEN` with your own key:

```yaml
# group_vars/all.yml  ← this is the file
mariadb_enterprise_token: "{{ lookup('env', 'MARIADB_ENTERPRISE_TOKEN') | default('xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx', true) }}"
```

Simplest: paste the token as the default string:

```yaml
mariadb_enterprise_token: "{{ lookup('env', 'MARIADB_ENTERPRISE_TOKEN') | default('PASTE-YOUR-CUSTOMER-KEY-HERE', true) }}"
```

Example (format only — this is not a real key):

```yaml
mariadb_enterprise_token: "{{ lookup('env', 'MARIADB_ENTERPRISE_TOKEN') | default('aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee', true) }}"
```

Do **not** put the key in `inventory/lab_nodes.yml`, `vars/galera_vms.yml`, or the Proxmox inventory. Those files are only host/IP/VMID. The installer always reads `mariadb_enterprise_token` from `group_vars/all.yml`.

### Option: environment variable instead of editing the file

If you prefer not to store the key in the YAML file:

```bash
export MARIADB_ENTERPRISE_TOKEN='xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'
cd /path/to/ansible_mariadb
./mariadb-lab.sh -c A -y
```

The env var **wins** over the YAML default. If the env var is unset, Ansible uses the value in `group_vars/all.yml`.

### What the lab does with the key

On each guest, Ansible writes the token to `/root/.mariadb_enterprise_token` and runs:

https://dlm.mariadb.com/enterprise-release-helpers/mariadb_es_repo_setup

If you leave `YOUR_MARIADB_ENTERPRISE_TOKEN` unchanged, repo setup returns an auth/download error and packages such as `mariadb-server` never install.

---

## 6. Install (one-time)

Run these on the **control node** (your laptop or the Proxmox host). Then `cd` into this `ansible_mariadb/` directory.

You need: **python3**, **ansible-playbook**, **sshpass**, and `ansible-galaxy` collections from `requirements.yml` (`community.general`, `ansible.posix`, `community.proxmox`).

### macOS

```bash
cd /path/to/ansible_mariadb
# python3: from python.org or `brew install python3` if `python3` is missing
pip3 install ansible
brew install hudochenkov/sshpass/sshpass
ansible-galaxy collection install -r requirements.yml
```

### Linux laptop

```bash
cd /path/to/ansible_mariadb
# Debian / Ubuntu:
sudo apt update
sudo apt install -y python3-pip sshpass
pip3 install --user ansible
# RHEL / Alma:
# sudo dnf install -y python3-pip sshpass
# pip3 install --user ansible

export PATH="$HOME/.local/bin:$PATH"
ansible-galaxy collection install -r requirements.yml
```

### On the Proxmox host

Copy this `ansible_mariadb/` folder onto the hypervisor (as **root**):

```bash
cd /path/to/ansible_mariadb
apt update
apt install -y ansible python3-pip sshpass
ansible-galaxy collection install -r requirements.yml
```

The script detects Proxmox when `/etc/pve` exists and `qm` is in `PATH`. Force a mode if auto-detect is wrong:

```bash
export LAB_CONTROL_NODE=remote     # Mac / Linux → SSH to Proxmox
export LAB_CONTROL_NODE=proxmox    # running ON the hypervisor
export LAB_CONTROL_NODE=auto       # default
```

---

## 7. How to use

Always run from this directory:

```bash
cd /path/to/ansible_mariadb
```

### Interactive menu (recommended)

```bash
./mariadb-lab.sh
```

1. Pick a **group** (Galera Cluster / HA, Async replication, MaxScale, …).
2. Pick a **scenario id** (`A`, `C`, `CREATE`, `REMOVE`, …).
3. Confirm with `y`.

Type `q` to go back or quit. Type `o` for **MariaDB ENT OLD Versions** (pick 10.2–10.6, then a curated scenario).

### List every option

```bash
./mariadb-lab.sh --list
```

### Run one option without the menu

```bash
./mariadb-lab.sh -c A -y
```

`-c` is the scenario id. `-y` skips the “Run this playbook now?” prompt.

### All script flags

| Flag | Meaning |
|------|---------|
| *(no flags)* | Interactive menu |
| `-c ID` / `--choice ID` | Run that scenario (`A`, `CREATE`, `REMOVE`, …) |
| `--mes VER` | Pin MariaDB Enterprise series (`10.5`, `10.6`, …) |
| `-l` / `--list` | Print the catalog and exit |
| `-k` / `--check` | Check that every catalog playbook file exists |
| `-d` / `--destroy` | With `REMOVE`: also purge VM disks |
| `-y` / `--yes` | Do not ask for confirmation |
| `-h` / `--help` | Help |
| `-- …` | Extra args passed to `ansible-playbook` |

Examples:

```bash
./mariadb-lab.sh -c CREATE -y
./mariadb-lab.sh -c C --mes 10.5 -y
./mariadb-lab.sh -c SSHKEYS -y
./mariadb-lab.sh -c REMOVE --destroy -y
./mariadb-lab.sh -c A -- -vv
```

### Call `ansible-playbook` yourself (optional)

```bash
source ./lib/control_node.env.sh
ansible-playbook playbooks/site.yml
```

You do not need this if you use `./mariadb-lab.sh`.

Logs are written under `logs/` (latest run: `logs/ansible-menu-latest.log`).

---

## 8. Available options

Each id is what you pass to `-c`. **VMs** is which of `node1`–`node4` the scenario uses.

Support colleagues: pick a drill from the [scenario matrix](docs/SCENARIO_MATRIX.md) (symptom / ticket → menu id).

### Ops helpers (use these around every lab)

| Id | What it does | VMs |
|----|----------------|-----|
| **CREATE** | Clone VMs, set hostname + static IP, populate `/etc/hosts` on all nodes, deploy SSH key, add MES repo only (no MariaDB install, no topology) | 1–4 |
| **SSHKEYS** | Deploy and prove the lab SSH key on guests that already exist. See [section 10](#10-ssh-key-passwordless-login) | 1–4 |
| **VERIFY** | Smoke check: SSH, key, `SELECT 1` if MariaDB is installed | 1–4 |
| **REMOVE** | Stop lab VMs. Add `--destroy` to delete disks | 1–4 |

### Galera Cluster / HA

| Id | What it does | VMs |
|----|----------------|-----|
| **A** | Galera multi-master (all nodes accept writes) | 1–3 |
| **I** | Galera on node1–3 + MaxScale on node4 | 1–4 |

### Async replication

| Id | What it does | VMs |
|----|----------------|-----|
| **C** | Classic async: 1 primary + 2 replicas | 1–3 |
| **D** | Semi-synchronous replication | 1–3 |
| **E** | Cascade chain: primary → mid → leaf | 1–3 |
| **F** | Delayed replica (`MASTER_DELAY`) | 1–3 |
| **G** | Manual switchover drill | 1–3 |
| **H** | Rebuild a replica from `mariadb-backup` | 1–2 |

### MaxScale routers / proxies

| Id | What it does | VMs |
|----|----------------|-----|
| **B** | MaxScale + 1 primary + 1 replica | 1–3 |
| **J** | MaxScale + 1 primary + 2 replicas | 1–4 |
| **N** | `readwritesplit` (SELECTs prefer replicas) | 1–4 |
| **O** | Schema sharding (`schemarouter`) | 1–4 |
| **P** | MaxScale auto-failover drill | 1–3 |
| **AB** | MaxScale hintfilter + regexfilter | 1–3 |
| **AC** | MaxScale `maxctrl` maintenance / drain | 1–3 |

### Support / recovery drills

| Id | What it does | VMs |
|----|----------------|-----|
| **Q** | Galera SST recovery (wipe datadir, rejoin) | 1–3 |
| **U** | Galera quorum loss + safe bootstrap | 1–3 |
| **V** | Galera IST rejoin (no datadir wipe) | 1–3 |
| **R** | Async replica repair (lab skip) | 1–2 |
| **Y** | Replica rebuild from backup (no skip counter) | 1–2 |
| **S** | Logical dump + binlog PITR | 1 |
| **W** | Physical backup + binlog PITR | 1 |
| **T** | Galera + async DR on node4 | 1–4 |
| **X** | Galera site down + promote async DR | 1–4 |

### Security / limits

| Id | What it does | VMs |
|----|----------------|-----|
| **Z** | MariaDB TLS (self-signed CA) | 1 |
| **USERS** | App RO/RW users + monitor least privilege | 1 |
| **AD** | `max_connections` exhaustion drill | 1 |

### Upgrades (FROM → TO in one run)

| Id | What it does | VMs |
|----|----------------|-----|
| **K** | MariaDB rolling upgrade (async topology) | 1–3 |
| **L** | MaxScale package upgrade | 1–3 |
| **M** | Galera / MES rolling upgrade | 1–3 |

Default upgrade path is **10.6 → 11.4** for MariaDB/Galera and **24.02 → 25.01** for MaxScale. Change the `upgrade_*` variables in `group_vars/all.yml` if you need another pair.

### Default lab map (after you keep the example IPs)

| Hostname | VMID | IP (example) | Typical role |
|----------|------|--------------|--------------|
| `node1` | `201` | `192.168.8.151` | Galera bootstrap / async primary / MaxScale / PITR |
| `node2` | `202` | `192.168.8.152` | Galera member / primary / mid replica |
| `node3` | `203` | `192.168.8.153` | Galera member / replica / leaf / delayed |
| `node4` | `204` | `192.168.8.154` | MaxScale / extra replica / shard / async DR |

### Family diagrams (default IPs)

One sketch per **family**, not one per menu id. Unused nodes in a scenario stay cloned but idle. Run only one option at a time.

#### Ops helpers — CREATE, SSHKEYS, VERIFY, REMOVE

Template is not a lab node. **CREATE** clones + IP + key + MES repo only. **SSHKEYS** / **VERIFY** do not change topology. **REMOVE --destroy** before switching families.

```mermaid
flowchart LR
  T["Template VMID 100"] --> N1["node1 201"]
  T --> N2["node2 202"]
  T --> N3["node3 203"]
  T --> N4["node4 204"]
```

#### Galera Cluster / HA — A, I

**A** writes on node1–3. **I** puts MaxScale on node4 so the app never talks to DB nodes. Galera drills **Q / U / V** and upgrade **M** reuse the **A** mesh.

```mermaid
flowchart LR
  subgraph A["A Galera"]
    a1[node1] --- a2[node2]
    a2 --- a3[node3]
    a3 --- a1
  end
  subgraph I["I Galera plus MaxScale"]
    APP[App] --> MX["node4 MaxScale"]
    MX --> i1[node1]
    MX --> i2[node2]
    MX --> i3[node3]
    i1 --- i2
    i2 --- i3
    i3 --- i1
  end
```

#### Async replication — C, D, E, F, G, H

**C / D / G** and upgrade **K** are a star (primary + two replicas). **E** is a chain. **F** delays node3. **H / R / Y** use only node1–2.

```mermaid
flowchart LR
  subgraph STAR["C D G K"]
    c1[node1 primary] --> c2[node2 replica]
    c1 --> c3[node3 replica]
  end
  subgraph CAS["E cascade"]
    e1[node1] --> e2[node2 mid] --> e3[node3 leaf]
  end
  subgraph DEL["F delayed"]
    f1[node1] --> f2[node2 hot]
    f1 -->|"MASTER_DELAY"| f3[node3 delayed]
  end
  subgraph PAIR["H R Y"]
    h1[node1 primary] --> h2[node2 replica]
  end
```

#### MaxScale routers / proxies — B, J, N, O, P, AB, AC

**B / P / AB / AC** and upgrade **L**: MaxScale on node1, primary on node2, one replica on node3. **J / N**: two replicas (node3–4). **O**: three independent shards behind schemarouter.

```mermaid
flowchart LR
  subgraph Bfam["B P AB AC L"]
    bApp[App] --> bMx[node1 MaxScale]
    bMx --> bP[node2 primary]
    bMx --> bR[node3 replica]
    bP --> bR
  end
  subgraph JN["J N"]
    jApp[App] --> jMx[node1 MaxScale]
    jMx --> jP[node2 primary]
    jMx --> jR3[node3 replica]
    jMx --> jR4[node4 replica]
  end
  subgraph O["O schemarouter"]
    oApp[App] --> oMx[node1 MaxScale]
    oMx --> o2["node2 customer_01"]
    oMx --> o3["node3 customer_02"]
    oMx --> o4["node4 customer_03"]
  end
```

#### Support / recovery — Q, U, V, R, Y, S, W, T, X

**Q / U / V** break and repair the Galera mesh. **R / Y** repair or rebuild a replica. **S / W** are PITR on node1. **T** keeps Galera plus an async DR copy on node4; **X** promotes that DR if the Galera site is down.

```mermaid
flowchart LR
  subgraph Gdrill["Q U V"]
    q1[node1] --- q2[node2]
    q2 --- q3[node3]
    q3 --- q1
  end
  subgraph PITR["S W"]
    s1[node1] --- bak["dump or mariadb-backup plus binlog"]
  end
  subgraph DR["T X"]
    d1[node1] --- d2[node2]
    d2 --- d3[node3]
    d3 --- d1
    d1 -->|"async DR"| d4[node4]
  end
```

#### Security / limits — Z, USERS, AD

All three run on **node1** only (TLS client, least-privilege users, `max_connections` / ERROR 1040).

```mermaid
flowchart LR
  APP[App] -->|"TLS Z"| N[node1]
  RO[app_ro] --> N
  RW[app_rw] --> N
  MON[monitor] --> N
  AD["AD max_connections"] --> N
```

#### Upgrades — K, L, M

One run installs FROM, then rolls to TO. Default path: MariaDB/Galera **10.6 → 11.4**, MaxScale **24.02 → 25.01**. Layout matches the family above: **K** = async star, **L** = MaxScale **B**, **M** = Galera **A**.

```mermaid
flowchart LR
  K["K async star"] --> K2["10.6 to 11.4"]
  L["L MaxScale B"] --> L2["24.02 to 25.01"]
  M["M Galera A"] --> M2["10.6 to 11.4"]
```

---

## 9. Typical workflow

```bash
cd /path/to/ansible_mariadb

# 1) Prepare the base VM (section 3).
#    Edit the four files (section 4) and paste your customer key (section 5).

# 2) Create empty lab VMs (optional; every topology also clones if VMs are missing)
./mariadb-lab.sh -c CREATE -y

# 3) Build one scenario (example: Galera)
./mariadb-lab.sh -c A -y

# 4) SSH in without a password (see section 10)

# 5) Before the next scenario, destroy the lab VMs
./mariadb-lab.sh -c REMOVE --destroy -y

# 6) Run the next scenario from scratch
./mariadb-lab.sh -c C -y
```

`CREATE` is optional. Topology options (`A`, `C`, `B`, …) clone VMs themselves if the VMIDs are free. If the VMIDs **already exist**, clone is skipped and the rest of the playbook still runs.

---

## 10. SSH key (passwordless login)

You do **not** create a TLS/SSL certificate for this. The lab uses an **SSH keypair** so you (and Ansible) can log into `node1`–`node4` **without typing the guest password** after the key is installed.

The password (`guest_password` in `group_vars/all.yml`) is still required **the first time**, because the public key is not on the clones yet. After `CREATE`, `SSHKEYS`, or any topology run, the public key is on every node.

### Does the script copy the key to each node?

**Yes.** Playbook [`playbooks/ssh_deploy_keys.yml`](playbooks/ssh_deploy_keys.yml) copies the **public** key into each guest’s `~/.ssh/authorized_keys` (root by default).

It runs automatically at the end of:

| When | Playbook |
|------|----------|
| After clone / guest-agent IP | [`01_clone_vms.yml`](playbooks/01_clone_vms.yml) (imported by **CREATE** and every `site-*.yml`) |
| After static IP is persisted | [`02_set_static_ip.yml`](playbooks/02_set_static_ip.yml) (same sites; idempotent) |
| On demand | menu **SSHKEYS** → `./mariadb-lab.sh -c SSHKEYS -y` |

The **private** key never leaves the control node. Only the `.pub` line is copied to the VMs.

Password SSH stays enabled as a fallback (`lab_ssh_disable_password: false`). Do not set that to `true` unless you are sure the key works on every node.

### How the key is created (automatic)

You normally do nothing. The first time you run `./mariadb-lab.sh`, [`lib/control_node.env.sh`](lib/control_node.env.sh) sources [`lib/ensure_lab_ssh_key.sh`](lib/ensure_lab_ssh_key.sh), which creates this pair if it is missing:

| File | Role |
|------|------|
| `.ssh/id_ed25519_lab` | **Private** key — stays on your laptop / Proxmox control node |
| `.ssh/id_ed25519_lab.pub` | **Public** key — this is what gets copied to each node |
| `.ssh/config` | Written by `ssh_deploy_keys.yml` so `ssh node1` uses the lab key |

Equivalent of what the script runs (empty passphrase, required for Ansible):

```bash
mkdir -p .ssh
chmod 700 .ssh
ssh-keygen -t ed25519 -f .ssh/id_ed25519_lab -N "" -C "mariadb-lab@$(hostname)"
```

Do **not** overwrite an existing pair. If the files already exist, the script leaves them alone.

### Manual create (only if you want to do it yourself)

```bash
cd /path/to/ansible_mariadb
mkdir -p .ssh && chmod 700 .ssh
ssh-keygen -t ed25519 -f .ssh/id_ed25519_lab -N "" -C "mariadb-lab"
```

Then deploy and prove it:

```bash
./mariadb-lab.sh -c SSHKEYS -y
```

`SSHKEYS` will also create the pair if it is missing (`ssh-keygen` inside the playbook).

### How to log in without a password

After a successful deploy:

```bash
# Uses .ssh/config generated by ssh_deploy_keys.yml
ssh -F .ssh/config node1

# Or pass the key explicitly
ssh -i .ssh/id_ed25519_lab root@192.168.8.151
```

Replace `192.168.8.151` with **your** `node1` IP from `inventory/lab_nodes.yml`.

### How to validate that the key is on every node

**Option A — let the playbook prove it (recommended)**

```bash
./mariadb-lab.sh -c SSHKEYS -y
```

That playbook SSHs to each host in `lab_nodes` with `BatchMode=yes` (no password prompt). Success prints `KEY_AUTH_OK` per node. If any host rejects the key, the playbook **fails**.

**Option B — check by hand**

```bash
# Must print KEY_AUTH_OK with NO password prompt
ssh -i .ssh/id_ed25519_lab -o BatchMode=yes -o IdentitiesOnly=yes \
  -o StrictHostKeyChecking=no root@192.168.8.151 echo KEY_AUTH_OK

ssh -i .ssh/id_ed25519_lab -o BatchMode=yes -o IdentitiesOnly=yes \
  -o StrictHostKeyChecking=no root@192.168.8.152 echo KEY_AUTH_OK

# Repeat for node3 / node4
```

`BatchMode=yes` means: if it asks for a password, the key is **not** installed (or you used the wrong key).

On the guest you should see your public key in `/root/.ssh/authorized_keys`.

**Option C — smoke check**

```bash
./mariadb-lab.sh -c VERIFY -y
```

`VERIFY` checks SSH reachability and key BatchMode (and `SELECT 1` if MariaDB is already installed).

### If key login still asks for a password

1. Confirm `.ssh/id_ed25519_lab` and `.pub` exist on the control node.
2. Re-run `./mariadb-lab.sh -c SSHKEYS -y` (needs the guest password one more time to install the key).
3. Confirm `guest_user` / `guest_password` in `group_vars/all.yml` match the template.
4. Confirm you are targeting the IPs in `inventory/lab_nodes.yml`.

---

## 11. If something fails

1. Read the log: `logs/ansible-menu-latest.log`.
2. If CREATE fails on **guest-agent** or **SSH timeout**, the base VM is missing packages or the agent is not running. Fix the template using [section 3](#3-prepare-the-base-vm-required-for-create), then `REMOVE --destroy` and run `CREATE` again.
3. Confirm the four files in [section 4](#4-what-you-must-change) match **your** Proxmox (IP, VMID, password).
4. If install fails on `mariadb_es_repo_setup`, 401, or “token”, you did not set the customer key (or it is invalid). Put it in [`group_vars/all.yml`](group_vars/all.yml) as `mariadb_enterprise_token` — [section 5](#5-mariadb-enterprise-customer-key-required-for-installs).
5. If SSH still asks for a password, the public key is not on that node. Run `./mariadb-lab.sh -c SSHKEYS -y` and follow [section 10](#10-ssh-key-passwordless-login).
6. Destroy and retry:

```bash
./mariadb-lab.sh -c REMOVE --destroy -y
./mariadb-lab.sh -c A -y
```

7. Some options in this version may still fail. That is expected; later versions will fix them. Open `./mariadb-lab.sh --help` or `./mariadb-lab.sh --list` if you need the flag list again.

---

## 12. Scripts and playbooks (internal map)

Colleagues only need `./mariadb-lab.sh`. This section is for anyone who must see **what that script calls**.

### Layout

```text
ansible_mariadb/
  mariadb-lab.sh          # only entry point (menu + logging)
  ansible.cfg             # defaults (inventory, SSH args)
  requirements.yml        # Ansible collections
  group_vars/all.yml      # credentials, token, versions, network
  vars/
    galera_vms.yml        # clone map (name / VMID / IP)
    lab_menu.yml          # catalog consumed by mariadb-lab.sh
    packages.yml          # per-OS package lists
  inventory/
    lab_nodes.yml         # guests + scenario groups
    proxmox_remote.yml    # laptop → Proxmox over SSH
    proxmox_local.yml     # Ansible running ON Proxmox
  lib/
    control_node.env.sh   # pick inventory; create SSH key if missing
    ensure_lab_ssh_key.sh # ssh-keygen for .ssh/id_ed25519_lab
  playbooks/
    site-*.yml / site.yml # one orchestrator per scenario (see section 8)
    01_*.yml, 02_*.yml…   # shared steps imported by sites
    ssh_deploy_keys.yml   # copy pubkey to every node + BatchMode check
  tasks/                  # reusable install / OS detect / upgrade tasks
  templates/              # MariaDB / MaxScale / network .j2 files
  logs/                   # ansible-menu-*.log
  .ssh/                   # lab keypair (created on first run; not shared)
```

### Scripts (shell)

| Script | What it does |
|--------|----------------|
| [`mariadb-lab.sh`](mariadb-lab.sh) | Reads `vars/lab_menu.yml`, runs `ansible-playbook playbooks/<site>`, tees logs, checks PLAY RECAP |
| [`lib/control_node.env.sh`](lib/control_node.env.sh) | Sets `ANSIBLE_INVENTORY` (remote vs on-Proxmox), sources the key helper |
| [`lib/ensure_lab_ssh_key.sh`](lib/ensure_lab_ssh_key.sh) | Creates `.ssh/id_ed25519_lab` once if missing |

There are **no** per-scenario `run_site*.sh` wrappers in this package. Every option goes through `mariadb-lab.sh`.

### Shared playbooks (used by almost every site)

Every topology `site-*.yml` is an orchestrator: it **imports** these steps in order (clone → IP → install → configure → evidence).

| Playbook | Role |
|----------|------|
| [`01_clone_vms.yml`](playbooks/01_clone_vms.yml) | `qm clone` from `proxmox_template_vmid`, start VMs, qemu-guest-agent static IP, then import `ssh_deploy_keys.yml` |
| [`02_set_static_ip.yml`](playbooks/02_set_static_ip.yml) | Persist IP/hostname; populate `/etc/hosts` with all lab nodes; import `ssh_deploy_keys.yml` again |
| [`ssh_deploy_keys.yml`](playbooks/ssh_deploy_keys.yml) | Create key if missing, copy `.pub` to each node `authorized_keys`, prove `BatchMode` SSH |
| [`03_mariadb_enterprise_repo.yml`](playbooks/03_mariadb_enterprise_repo.yml) | Customer key → MES repo + Galera packages (used by Galera sites) |
| [`bootstrap_mes_repo.yml`](playbooks/bootstrap_mes_repo.yml) | MES repo only (CREATE helper; no Server install) |
| [`04_configure_galera.yml`](playbooks/04_configure_galera.yml) | wsrep config + bootstrap |
| [`05_galera_evidence_crud.yml`](playbooks/05_galera_evidence_crud.yml) | Demo DB + CRUD proof on Galera |
| [`site-create-vms.yml`](playbooks/site-create-vms.yml) | CREATE: clone + IP + SSH key + MES repo, no topology |
| [`site-remove-vms.yml`](playbooks/site-remove-vms.yml) | REMOVE: stop; `--destroy` purges disks |
| [`site-verify.yml`](playbooks/site-verify.yml) | VERIFY: SSH / key / optional `SELECT 1` |

### Scenario orchestrators (`site-*.yml`)

`./mariadb-lab.sh --list` is the live catalog. Mapping (id → playbook) is in [`vars/lab_menu.yml`](vars/lab_menu.yml) and [section 8](#8-available-options).

| Id | Orchestrator under `playbooks/` |
|----|----------------------------------|
| A | `site.yml` |
| B | `site-maxscale.yml` |
| C | `site-replication-3-nodes.yml` |
| D | `site-semisync.yml` |
| E | `site-cascade.yml` |
| F | `site-delayed.yml` |
| G | `site-switchover.yml` |
| H | `site-backup-rebuild.yml` |
| I | `site-galera-maxscale.yml` |
| J | `site-maxscale-2replicas.yml` |
| K | `site-upgrade-mariadb.yml` |
| L | `site-upgrade-maxscale.yml` |
| M | `site-upgrade-galera.yml` |
| N | `site-maxscale-rwsplit.yml` |
| O | `site-maxscale-schemarouter.yml` |
| P | `site-maxscale-failover.yml` |
| Q | `site-galera-sst-recovery.yml` |
| R | `site-replica-repair.yml` |
| S | `site-pitr.yml` |
| T | `site-galera-async-dr.yml` |
| U | `site-galera-quorum.yml` |
| V | `site-galera-ist.yml` |
| W | `site-backup-pitr.yml` |
| X | `site-galera-dr-failover.yml` |
| Y | `site-replica-rebuild.yml` |
| Z | `site-tls.yml` |
| USERS | `site-users-grants.yml` |
| AB | `site-maxscale-filters.yml` |
| AC | `site-maxscale-ops.yml` |
| AD | `site-connection-limits.yml` |
| CREATE | `site-create-vms.yml` |
| SSHKEYS | `ssh_deploy_keys.yml` |
| VERIFY | `site-verify.yml` |
| REMOVE | `site-remove-vms.yml` |

### Step playbooks (prefix = scenario)

Each orchestrator imports short step files. Prefix tells you which lab they belong to:

| Prefix | Scenario |
|--------|----------|
| `ms_` | B MaxScale + 1 replica |
| `r3_` | C async 3 nodes |
| `ss_` | D semi-sync |
| `cas_` | E cascade |
| `del_` | F delayed replica |
| `sw_` | G switchover |
| `bak_` | H backup rebuild |
| `gm_` | I Galera + MaxScale |
| `mx2_` | J MaxScale + 2 replicas |
| `upg_mdb_` / `upg_mx_` / `upg_gal_` | K / L / M upgrades |
| `rws_` | N readwritesplit |
| `sh_` | O schemarouter |
| `fo_` | P MaxScale failover |
| `gsr_` | Q Galera SST |
| `rr_` | R replica repair |
| `pitr_` | S logical PITR |
| `gad_` | T Galera + async DR |
| `gq_` | U Galera quorum |
| `gist_` | V Galera IST |
| `bp_` | W physical backup + PITR |
| `gdf_` | X DR promote |
| `yrb_` | Y replica rebuild |
| `tls_` | Z TLS |
| `ug_` | USERS |
| `mxf_` | AB MaxScale filters |
| `mxo_` | AC MaxScale ops |
| `cl_` | AD connection limits |

Typical step names: `_03_install`, `_04_configure`, `_05`/`_06` drill or evidence, `_howto` (prints how to test).

### Shared tasks and templates

| Path | Role |
|------|------|
| [`tasks/detect_os.yml`](tasks/detect_os.yml) | OS family/version; fail fast if unsupported |
| [`tasks/install_mariadb_server.yml`](tasks/install_mariadb_server.yml) | MES packages using the customer key |
| [`tasks/install_maxscale.yml`](tasks/install_maxscale.yml) | MaxScale packages |
| [`tasks/reapply_mes_repo.yml`](tasks/reapply_mes_repo.yml) | Re-run repo setup (upgrades) |
| [`tasks/upgrade_mes_packages.yml`](tasks/upgrade_mes_packages.yml) | Rolling MariaDB/Galera package upgrade |
| [`tasks/upgrade_maxscale_packages.yml`](tasks/upgrade_maxscale_packages.yml) | MaxScale package upgrade |
| `templates/*.j2` | `wsrep.cnf`, primary/replica CNF, MaxScale CNF, netplan/NM/ifupdown |

Open any `playbooks/site-*.yml` to see the exact `import_playbook` order for that lab.

---

## License / use

Internal MariaDB lab automation. Share with colleagues who have a Proxmox lab and a MariaDB Enterprise download token. Do not point this at production.
