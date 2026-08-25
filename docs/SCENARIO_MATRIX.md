# Scenario matrix (ticket → lab)

**Created by:** Luis Contreras

Map a support symptom to a menu id. How to run the lab: [`../README.md`](../README.md). Live catalog: `./mariadb-lab.sh --list`.

**Clean switch:** tear down with `REMOVE --destroy` before changing scenario family. Existing VMIDs skip `qm clone`, but topology sites still install and reconfigure. Health only → **VERIFY**. Keys only → **SSHKEYS**. Empty guests + MES repo → **CREATE**.

After **CREATE** (or any topology), each guest has all lab nodes in `/etc/hosts` (`node1`–`node4` from `vars/galera_vms.yml`), so you can `ssh node2` or `ping node3` by short name.

| Symptom / ticket theme | Menu | Playbook | What you prove |
|------------------------|------|----------|----------------|
| Need HA multi-master | **A** | `site.yml` | Galera size=3 Synced, write anywhere |
| App must not hit DB nodes | **I** | `site-galera-maxscale.yml` | Galera + MaxScale entry |
| Classic async lag / replicas | **C** | `site-replication-3-nodes.yml` | GTID replicas catch up |
| Safer commits than async | **D** | `site-semisync.yml` | Semi-sync ACK |
| Cascade topology | **E** | `site-cascade.yml` | mid → leaf chain |
| Undo window after bad write | **F** | `site-delayed.yml` | `MASTER_DELAY` |
| Manual promote replica | **G** | `site-switchover.yml` | Switchover drill |
| Rebuild replica from backup | **H** / **Y** | `site-backup-rebuild.yml` / `site-replica-rebuild.yml` | H = pair rebuild; Y = no skip-counter |
| MaxScale basics | **B** / **J** | `site-maxscale.yml` / `site-maxscale-2replicas.yml` | RW/RO listeners |
| SELECTs must prefer replicas | **N** | `site-maxscale-rwsplit.yml` | `master_accept_reads=false` |
| Schema sharding | **O** | `site-maxscale-schemarouter.yml` | schemarouter |
| Primary crash, auto promote | **P** | `site-maxscale-failover.yml` | auto_failover |
| MaxScale filters / hints | **AB** | `site-maxscale-filters.yml` | hintfilter + regexfilter |
| maxctrl maintenance / drain | **AC** | `site-maxscale-ops.yml` | ops without full rebuild |
| Joiner lost datadir | **Q** | `site-galera-sst-recovery.yml` | SST rejoin |
| Cluster lost quorum | **U** | `site-galera-quorum.yml` | safe bootstrap |
| Short outage, expect IST | **V** | `site-galera-ist.yml` | IST (no wipe) |
| Conflicting replica write | **R** | `site-replica-repair.yml` | lab skip (teaching only) |
| Accidental DROP (logical) | **S** | `site-pitr.yml` | dump + binlog |
| Accidental DROP (physical) | **W** | `site-backup-pitr.yml` | mariadb-backup + binlog |
| Async DR copy of Galera | **T** | `site-galera-async-dr.yml` | node4 follows node1 |
| Primary site down, promote DR | **X** | `site-galera-dr-failover.yml` | stop Galera, promote node4 |
| Require TLS clients | **Z** | `site-tls.yml` | `REQUIRE SSL` user |
| Least-privilege users | **USERS** | `site-users-grants.yml` | app_ro / app_rw / monitor |
| Too many connections | **AD** | `site-connection-limits.yml` | ERROR 1040 |
| Rolling MES upgrade | **K** | `site-upgrade-mariadb.yml` | FROM → TO async |
| MaxScale package upgrade | **L** | `site-upgrade-maxscale.yml` | FROM → TO proxy |
| Galera rolling upgrade | **M** | `site-upgrade-galera.yml` | FROM → TO Galera |
| Guests reachable? (no install) | **VERIFY** | `site-verify.yml` | SSH / key / `SELECT 1` |
| Keys missing | **SSHKEYS** | `ssh_deploy_keys.yml` | authorized_keys + BatchMode |
| Need empty guests + MES repo | **CREATE** | `site-create-vms.yml` | clone / IP / keys / repo only |
| Reset lab VMs | **REMOVE** | `site-remove-vms.yml` | stop or destroy |

```bash
./mariadb-lab.sh --list
./mariadb-lab.sh -c VERIFY -y
./mariadb-lab.sh -c U -y
./mariadb-lab.sh -c REMOVE -y --destroy
```
