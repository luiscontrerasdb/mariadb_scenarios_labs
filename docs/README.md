# Documentation index

| Doc | Audience | Contents |
|-----|----------|----------|
| [`../README.md`](../README.md) | Operators | All `playbooks/site-*.yml` usage (§5), scenarios A-AD + USERS, control node, SSH dual auth, lab menu, **VM reuse rules** |
| [`SCENARIO_MATRIX.md`](SCENARIO_MATRIX.md) | Operators / trainers | Symptom/ticket → menu id → playbook |
| [`SUPPORTED_OS.md`](SUPPORTED_OS.md) | Operators / packagers | Supported distros, detection, network backends *(local lab copy)* |
| [`BOOTSTRAP.md`](BOOTSTRAP.md) | Operators | Manual Galera bootstrap fallback *(local lab copy)* |

**Layout policy:** keep the current multi-file Ansible tree (one `site-*.yml` per scenario + shared step playbooks + split vars/inventory).

**VM map (defaults):** node1-4 = VMIDs 201-204 / IPs `192.168.8.151`-`154`.

**Lab menu:** `./mariadb-lab.sh` - catalog in `vars/lab_menu.yml`. Menu groups include **Galera Cluster / HA**, Async replication, MaxScale, etc.

| ID | Role |
|----|------|
| **CREATE** | Clone (if needed) + IP + `/etc/hosts` + keys + MES **repo only** |
| **SSHKEYS** | Deploy + validate lab SSH keys only |
| **VERIFY** | Smoke SSH / key / MariaDB (no topology change) |
| **REMOVE** | Stop / destroy lab VMs |

**Guest /etc/hosts:** after CREATE or any topology, each VM lists all lab nodes (`node1`-`node4` from `vars/galera_vms.yml`).

**Workspace:** open [`ansible_mariadb.code-workspace`](../ansible_mariadb.code-workspace) in VS Code / Cursor.
