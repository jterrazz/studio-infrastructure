# Operating

What to run when something is down, how to rebuild from nothing, how the data
is saved and restored, and the gestures that rotate a credential. Where each secret lives is
[Secrets](../reference/secrets.md), the boundary is
[Security](../concepts/security.md), and the rules a change follows are
[Develop](develop.md).

## Reaching the cluster

```bash
orb -m studio-infrastructure -u root kubectl get pod -A   # from the Mac, always
ssh root@studio-infrastructure@orb                        # OrbStack's SSH proxy
export KUBECONFIG=./kubeconfig.yaml                         # from a tailnet client
```

Every `make deploy` writes `kubeconfig.yaml` with the node's MagicDNS name as
its server, so it works only from the tailnet; `make kubeconfig` rewrites it
without a deploy. The `orb` SSH alias needs `~/.orbstack/ssh/config`, which is
why `inventories/orbstack.yml` passes it explicitly.

## Troubleshooting

```bash
kubectl get pod -A | grep -v Running ; helm list -A --failed ; kubectl get certificate -A
make smoke                                     # the platform contract, from the Mac
make diff                                      # what the next platform deploy changes (tailnet)
./src/scripts/helmfile.sh diff -l name=grafana     # one release

# cert-manager after k3s churn: the webhook and cainjector lose the API; restart all three
kubectl rollout restart -n services-networking \
  deploy/cert-manager deploy/cert-manager-webhook deploy/cert-manager-cainjector

# the tunnel
kubectl logs -n services-networking deploy/cloudflared --tail=30 | grep -E 'Registered|edge'

# a public host that does not resolve: external-dns writes its record off the IngressRoute
kubectl logs -n services-networking deploy/external-dns --tail=20
kubectl get ingressroute -A -o custom-columns=NAME:.metadata.name,EP:.spec.entryPoints

# no pod logs in VictoriaLogs: the collector tails /var/log/pods itself
kubectl logs -n services-telemetry deploy/otel-collector | grep -iE 'permission denied|file_log|k8s_attributes'

# a fleet-wide ImagePullBackOff: on the node, the registry must resolve to a 100.x address
getent hosts registry.internal.jterrazz.com ; tailscale status
```

Logs are queried in Grafana's VictoriaLogs datasource in
[LogsQL](https://docs.victoriametrics.com/victorialogs/logsql/), not LogQL:
`{k8s.namespace.name="services-analytics"}`, `{app="openpanel-api"} error`,
`{app="openpanel-api"} | stats by (k8s.container.name) count()`. The stream fields are
`k8s.namespace.name`, `k8s.pod.name`, `k8s.container.name` and `app`; every
other attribute filters without narrowing the scan.

A failed release stays failed: the next apply diffs against the failed
revision and skips it. Read `helm history <release> -n <ns>`, fix the cause,
then run `helmfile sync -l name=<release>` on the node, which does not diff.

**Tailscale identity collision.** A VM recreated without `tailscale logout`
joins as `studio-infrastructure-2` and every private hostname breaks. Delete
the stale device in the Tailscale admin console, or rename the new one:

```bash
curl -H "Authorization: Bearer $TS_API_KEY" -X POST \
  "https://api.tailscale.com/api/v2/device/<id>/name" -d '{"name":"studio-infrastructure"}'
```

A node back **logged out** after a reboot logs itself in through
`tailscale-autoauth.service`; if it did not, read that unit's journal first.

### DNS on the VM

OrbStack's DHCP hands out a resolver (`0.250.250.200`) that drops queries;
`roles/resolved` removes it (ADR-004). kubelet hands CoreDNS and every pod
`/etc/rancher/k3s/resolv.conf`, which `roles/k3s` renders from
`dns_upstreams`, with no search domain (ADR-040); `/etc/resolv.conf` always
shows the 127.0.0.53 stub:

```bash
orb -m studio-infrastructure -u root cat /etc/rancher/k3s/resolv.conf   # dns_upstreams, no search line
orb -m studio-infrastructure -u root resolvectl status eth0             # no "DNS Servers:" line
make test-host                                                          # specs/host/dns: each upstream and CoreDNS answer
```

A pod's `EAI_AGAIN` the node does not see is an upstream refusing: CoreDNS
passes the `REFUSED` on, musl retries it into `EAI_AGAIN`, systemd-resolved
switches server. CoreDNS counts it per upstream, without its log plugin:

```bash
kubectl -n kube-system port-forward deploy/coredns 9153 &
curl -s localhost:9153/metrics | grep 'coredns_proxy_request_duration_seconds_count'   # rcode per `to`
```

### Objects that need a gesture before they move

- **Use fully-qualified CRD names** with kubectl: `certificate.cert-manager.io`,
  `ingressroute.traefik.io`.
- **The cluster's own objects are a release** (`charts/cluster`): a file removed
  is an object removed on the next deploy, except a namespace, which
  `helm.sh/resource-policy: keep` leaves standing with its data; delete one by
  hand. A unit whose folder is deleted stays installed, since the
  helmfile no longer renders it: `helm uninstall` its releases by hand, after
  checking its volumes are `Retain` (they are, always).
- **Helm adopts an existing object** only with the annotations
  `meta.helm.sh/release-name` and `meta.helm.sh/release-namespace` and the label
  `app.kubernetes.io/managed-by=Helm`. A Deployment whose selector changes
  cannot be adopted at all: delete it right before the deploy, an outage for
  that workload. Never do this to `zot`: the deploy workflow logs in to it
  first, so recreate it with `make deploy-platform` from the Mac.
- **Renaming a stateless unit** changes its release. Before merging, copy
  its Infisical folder to the derived path. Transfer any object that keeps
  its name to the new release. For agentgateway, record both ServiceAccount
  UIDs and run these two commands in order (L7).

  ```bash
  kubectl -n services-ai annotate sa mcp-client-founder mcp-client-agents meta.helm.sh/release-name=agentgateway --overwrite
  kubectl -n services-ai annotate sa mcp-client-founder mcp-client-agents helm.sh/resource-policy=keep --overwrite
  ```

  Set `priority: 1000` on both old IngressRoutes so requests stay on the
  old pod until the new one is ready. Add a temporary NetworkPolicy on each
  destination that still needs to admit the old unit label. The destination
  can receive its new policy before the gateway switches.

  After Deploy succeeds, verify the new owner and the `keep` annotation
  on both accounts before running `helm -n services-ai uninstall mcp-gateway --wait`.
  Check both UIDs against the ones recorded before the move. Remove the
  temporary policies, check both clients and retire the old Infisical folder.

### Test the tailnet path from a peer

cloudflared dials Traefik's ClusterIP, so a broken kube-system policy or a
masquerading tailscaled leaves the public sites up while every tailnet client,
CI included, is refused. Probe from a peer, never from the node, whose own
traffic never crosses `tailscale0`:

```bash
curl -sk -H "Host: registry.internal.jterrazz.com" https://<tailnet-ip>/v2/        # 401
curl -sk -H "Host: grafana.internal.jterrazz.com" https://<tailnet-ip>/api/health  # 200
```

If peers time out, `tcpdump -i any 'tcp port 443 and net 100.64.0.0/10'` on the
node shows the SYNs arriving on `tailscale0`, and `iptables -t nat -L
ts-postrouting` must list no MASQUERADE (`--snat-subnet-routes=false`, ADR-006).

## Repaving the cluster

```bash
# 0. Snapshot the fleet while the Deployments that name it still exist.
make -s redeploy-apps ARGS=--dry-run > ~/fleet-$(date +%F).txt

# 1. Stop the workloads: `systemctl stop k3s` leaves the containers writing.
orb -m studio-infrastructure -u root /usr/local/bin/k3s-killall.sh

# 2. Back up the data directory (or `make backup`).
tar -czf ~/k8s-data-$(date +%F).tar.gz -C ~/.studio-infrastructure data

# 3. Repave: the VM goes, the data directory on the Mac stays.
make destroy && make deploy

# 4. Rebuild every app onto the new cluster from the snapshot.
make redeploy-apps ARGS="--from $HOME/fleet-YYYY-MM-DD.txt"
```

Step 4 is required: the registry's blobs survive, no Helm release does. The
dispatches are staggered by 20s so the builds do not compete for the node's
memory. Each app's first deploy recreates its namespaces and volumes, labelled
with its repository.

## Backups

Two copies, both taken by the node (`roles/backup`), both encrypted with age to
one public key, both on the Mac under `~/studio/`:

| Copy     | When                           | Holds                                                                  | Stops           | Kept         |
| -------- | ------------------------------ | ---------------------------------------------------------------------- | --------------- | ------------ |
| export   | every night, 02:30             | every volume the way its content asks, `exports/<stamp>/`              | nothing         | seven nights |
| snapshot | the first Sunday of the month, 03:30 | a tar of the whole data tree but the registry, `backups/`        | every workload, two to four minutes | three |

The export
([ADR-031](../decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md))
reads the cluster each night: a volume mounted by a PostgreSQL pod is a
`pg_dumpall`, by a ClickHouse pod a `BACKUP`, and any other volume a tar of its
directory in which each SQLite database is a consistent copy. A new volume is
exported without anyone listing it. After a boot or a snapshot the export
waits up to ten minutes for the database pods; one that is still not ready
fails its volume's export and is never copied as files.

A volume is left out only by a decision: `storage.<volume>.backup: none` in its manifest (the
telemetry stores, the registry, OpenPanel's Redis, Plan's pre-migration
dumps), which the chart writes on the PV as `studio.jterrazz.com/backup: none`,
or a `staging` environment label. `backup_export_skip_volumes` in
`group_vars/all/backup.yml` skips a volume by name; it is empty.

A night holds one file per export, plus two that describe it:

```text
exports/20261215T023000Z/
├── index.tsv                                     file · kind · volume · namespace · image · bytes · ok|skipped|failed
├── counts.tsv.age                                the row counts read at the source, per export
├── plan-postgres.pgdumpall.sql.gz.age            postgres
├── openpanel-clickhouse.clickhouse.tar.age       clickhouse
├── example-api-prod-data.database_main.sqlite.sqlite.gz.age    sqlite, one per database
└── example-api-prod-data.files.tar.gz.age        files: the volume without its live databases
```

The snapshot
([ADR-024](../decisions/024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md))
is the only copy of the telemetry stores and the restore of last resort.

| Gesture                           | Does                                                                              |
| --------------------------------- | --------------------------------------------------------------------------------- |
| `make backup ARGS=--export`       | an export now                                                                     |
| `make export-drill`               | the restore drill on the newest night ([below](#the-restore-drill))               |
| `make backup`                     | a snapshot now: every workload stops for two to four minutes                      |
| `make backup ARGS=--verify`       | decrypts the newest snapshot with `BACKUP_AGE_IDENTITY` and lists what it holds   |

Freshness is two series node-exporter reads from
`/var/lib/node-exporter/textfile/` and VictoriaMetrics scrapes:
`studio_export_last_success_timestamp_seconds`, written only when every export
of a night succeeded (the `host-export-stale` rule, past 30 hours), and
`studio_snapshot_last_success_timestamp_seconds` (`host-snapshot-stale`, past
36 days). When the export alert fires, `journalctl -u studio-export` on the
node names the volume, and that night's `index.tsv` carries `failed` on its
line; the other volumes were still exported.

### The restore drill

`make export-drill` proves a night restores, on the Mac, touching nothing live.
It decrypts each export with `BACKUP_AGE_IDENTITY`, loads it into a throwaway
docker container of the image it was exported from (PostgreSQL, ClickHouse) or
opens it (SQLite, file archives), and compares row counts with the ones
recorded at the source. SQLite and file archives must match exactly; a
PostgreSQL or ClickHouse table may drift by ten rows or 2%, since the source
was live between its count and its dump. Run it after any change to the
export, and before trusting a night for a migration.

```bash
make export-drill                                  # the newest night
make export-drill ARGS="--night 20261215T023000Z"
make export-drill ARGS="--only postgres,sqlite"    # the ClickHouse container takes 1.5 GB
```

### A PostgreSQL major

An image swap alone leaves a server that refuses the old data directory
(ADR-019), so a major is a dump and restore around the deploy of the PR that
moves the image, one unit at a time. `src/scripts/postgres-major.sh` does
both halves; it reads no secret (it dumps and loads inside the pod, as
`POSTGRES_USER`).

```bash
# 0. The night's export is verified (make export-drill); the deploy workflow is quiet.
# 1. Every validated foreign key checked first (a violating row dumps but fails the load: refused
#    before anything stops), then writers stopped, pg_dumpall + exact row counts to ~/studio/backups/postgres-major/,
#    PostgreSQL stopped, PGDATA moved aside on the node (the rollback).
./src/scripts/postgres-major.sh prepare services-workspace plan-postgres plan-api plan-worker plan-web
# 2. Merge the unit's PR; CI deploys the new image on the empty directory (initdb).
# 3. Writers stopped again, what they created on the empty server dropped, the dump loaded,
#    every count compared with step 1, writers started. It stops, writers down, on any difference.
./src/scripts/postgres-major.sh restore services-workspace plan-postgres plan-api plan-worker plan-web
```

| Unit | PostgreSQL deployment | Writers |
| --- | --- | --- |
| plan | `services-workspace/plan-postgres` | `plan-api plan-worker plan-web` |
| paperclip | `services-ai/paperclip-postgres` | `paperclip` |
| openpanel | `services-analytics/openpanel-postgres` | `openpanel-api openpanel-worker openpanel-dashboard` |

Rollback, at any point: scale the writers and PostgreSQL to 0, move the
directory named in `<namespace>-<deployment>.moved` back to `pgdata`, revert
the PR (its deploy brings the old image back), and scale up. Once the unit has
run a day on the new major, delete the moved directory and the local dump.

## Restoring from backup

Restore one thing from an export; reach for the snapshot when a whole tree is
gone. Every command reads the private key from a file holding
`BACKUP_AGE_IDENTITY`; age is on the node (`orb -m studio-infrastructure -u
root`), which sees the exports under `/mnt/mac`. Stop the consumer first and
start it after, each time.

### PostgreSQL

`<volume>.pgdumpall.sql.gz.age`. The dump recreates roles and
databases, so it loads into an empty server: stop the pod, move the volume's
`pgdata/` aside, start the pod (the image runs `initdb`), then load. It
restores into the same or a newer major.

```bash
age -d -i <identity file> plan-postgres.pgdumpall.sql.gz.age | gunzip \
  | kubectl exec -i -n services-workspace deploy/plan-postgres -- sh -c 'psql -X -U "$POSTGRES_USER" -d postgres'
```

Two errors are expected and harmless, `role "<user>" already exists` and
`database "<name>" already exists`: `initdb` created both a moment earlier,
and the dump then sets the role's password and fills the database. Any other
`ERROR:` is a real one.

### ClickHouse

`<volume>.clickhouse.tar.age`. Put the archive back where
ClickHouse reads backups, as its user, and restore into a server that does not
hold the databases (`DROP DATABASE openpanel` first, or an emptied volume):

```bash
age -d -i <identity file> openpanel-clickhouse.clickhouse.tar.age \
  > /srv/studio/volumes/services/analytics/openpanel/clickhouse/backups/restore.tar
chown 101:101 /srv/studio/volumes/services/analytics/openpanel/clickhouse/backups/restore.tar
kubectl exec -n services-analytics deploy/openpanel-clickhouse -- \
  clickhouse-client --query "RESTORE ALL FROM File('restore.tar')"
rm /srv/studio/volumes/services/analytics/openpanel/clickhouse/backups/restore.tar
```

### SQLite

`<volume>.<path>.sqlite.gz.age`, where `database_main.sqlite` is
`database/main.sqlite`. Scale the app to zero, replace the file, and remove
the old database's `-wal` and `-shm`, which belong to the file being replaced:

```bash
age -d -i <identity file> example-api-prod-data.database_main.sqlite.sqlite.gz.age | gunzip \
  > /srv/studio/volumes/example-api-prod/database/main.sqlite
rm -f /srv/studio/volumes/example-api-prod/database/main.sqlite-{wal,shm}
```

Grafana's is `grafana-data.grafana.db.sqlite.gz.age`, restored to
`/var/lib/studio/volumes/services/telemetry/grafana/data/grafana.db` and owned by `472:472`.

### Files

`<volume>.files.tar.gz.age`: Plan's object store, Paperclip's home, and what
sits beside a SQLite database. It holds the volume's directory
without its live SQLite databases, so restore those from their own export:

```bash
age -d -i <identity file> paperclip-home.files.tar.gz.age | tar -xzf - -C /srv/studio/volumes/services/ai/paperclip/home
```

Paperclip is two exports of one night, `paperclip-postgres` and
`paperclip-home`: the home holds the key that decrypts what the database
stores, so restore both from the same stamp.

### The whole tree

From a snapshot. All persistent state is
`/srv/studio/volumes` on the node, a symlink to `~/studio/volumes`
on the Mac:

```bash
age -d -i <identity file> snapshot-<stamp>.tar.gz.age | tar -xzf - -C <target>
```

The registry is in neither copy: after restoring onto a new node,
`make redeploy-apps` rebuilds every image.

```text
data/
├── victoria-metrics/ · victoria-logs/ · victoria-traces/
├── registry/zot/        Zot's OCI store
├── openpanel/           postgres/ · clickhouse/ · redis/
├── plan/                postgres/ · objects/ · backups/
├── paperclip/           postgres/ · home/
├── openknowledge/ · studio-intelligence/ (cli-proxy-api's, its former name)
└── <app>-<env>/         one per application instance (<app>/ when shared)
```

Grafana's volume lives in the VM (`/var/lib/studio/volumes/services/telemetry/grafana/data`), and a repave
resets it: its database comes back from the nightly export, never from a
snapshot. Every directory here survives a repave, so deleting one is the
deletion the `Retain` policy protects against.

## Rotating credentials

Every folder below is in [the Infisical tree](../reference/secrets.md).

| What                       | How                                                                                                                                                                                                                                                                                                        |
| -------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Any Infisical-held secret  | Change it in Infisical. The operator resyncs every 5 minutes (its default; no CR sets `syncConfig`), and `kubectl delete pod -n services-secrets -l control-plane=controller-manager` forces it. A consumer reading it as env still needs a rollout restart, and a deploy secret a `make deploy-platform`. |
| `CLOUDFLARE_TUNNEL_TOKEN`  | A new connector token in Zero Trust, stored in `/services/networking/cloudflared`, a resync, then `kubectl rollout restart deploy/cloudflared -n services-networking`.                                                                                                                                               |
| `CLOUDFLARE_DNS01_TOKEN`   | A new token (Zone, DNS, Edit on `jterrazz.com`) in `/host`, then `make deploy-platform`, which rewrites `cloudflare-api-token`; revoke the old one.                                                                                                                                       |
| `CLOUDFLARE_RECORDS_TOKEN` | A new token (Zone, DNS, Edit on every public zone; Account, Cloudflare Tunnel, Edit) in `/services/networking/external-dns`, a resync, then `kubectl rollout restart deploy/external-dns -n services-networking`; revoke the old one.                                                                                 |
| The registry accounts      | Two accounts overlapping, never a swap: [below](#rotating-the-registry-password).                                                                                                                                                                                                                          |
| CI deploy SSH key          | `ssh-keygen -t ed25519`, the public half into `security_ci_deploy_pubkey`, `gh secret set CI_DEPLOY_SSH_PRIVATE -R jterrazz/studio-infrastructure`, then `make deploy`.                                                                                                                                    |

### A deleted managed Secret does not come back

The operator caches the Infisical ETag per `InfisicalSecret` and writes nothing
while the value is unchanged (`Secrets unchanged (server ETag match), skipping
reconciliation`), and with `creationPolicy: Orphan` it never checks that the
Secret it created still exists. A Secret deleted by hand stays gone while the
CR reports `Ready`. Change the value in Infisical, or recreate the CR:

```bash
kubectl get infisicalsecret <name> -n <ns> -o yaml > /tmp/cr.yaml   # keeps the Helm annotations
kubectl delete -f /tmp/cr.yaml && kubectl apply -f /tmp/cr.yaml && rm -f /tmp/cr.yaml
```

### Rotating the registry password

The push account authenticates CI's pushes and the chart publish; the
read-only account every kubelet pull. A single swap breaks whichever side has
not caught up, and one of those is the pipeline that would fix it. So the
accounts overlap: add the new one, move everything onto it, drop the old one.
The push account's name alternates between `deploy` and `deploy-next`, the two
names Zot grants write to; any other name only reads. Never print a value: read
it from Infisical and pass it through the environment.

1. **Add the new account to the server by hand.** The live names:

   ```bash
   kubectl get secret registry-auth -n services-registry \
     -o jsonpath='{.data.htpasswd}' | base64 -d | cut -d: -f1
   ```

   Append the new name's line, the password on stdin, never as an argument:

   ```bash
   kubectl get secret registry-auth -n services-registry \
     -o jsonpath='{.data.htpasswd}' | base64 -d > /tmp/htpasswd
   printf '%s' "$NEW_REGISTRY_PASSWORD" | htpasswd -niB "$NEW_REGISTRY_USERNAME" >> /tmp/htpasswd
   kubectl create secret generic registry-auth -n services-registry \
     --from-file=htpasswd=/tmp/htpasswd --dry-run=client -o yaml | kubectl apply -f -
   rm -f /tmp/htpasswd
   kubectl rollout restart deploy/zot -n services-registry   # Zot reads it at start
   ```

2. **Store the new pair in `studio-ci`**, generated without whitespace: a
   netrc line cannot carry one.

3. **Resync** with `kubectl delete pod -n services-secrets -l
control-plane=controller-manager`; no app redeploy is needed.

4. **Verify every namespace is fresh**: identical versions mean one Infisical
   revision, and every CR must be `Ready`. A `Ready` CR whose Secret is absent
   is [the ETag trap](#a-deleted-managed-secret-does-not-come-back): recreate it.

   ```bash
   kubectl get secret registry-credentials -A \
     -o custom-columns='NS:.metadata.namespace,VERSION:.metadata.annotations.secrets\.infisical\.com/version'
   kubectl get infisicalsecret -A
   ```

5. **Drop the old account**: a platform deploy regenerates `registry-auth` from
   Infisical alone. Restart the registry, then list the names again.

   ```bash
   gh workflow run deploy.yaml -R jterrazz/studio-infrastructure   # or make deploy-platform
   kubectl rollout restart deploy/zot -n services-registry
   ```

The workflow logs in to the registry before anything else, so it is safe while
both accounts are live, and only then.

## Registry garbage collection

Zot collects on its own: every 6h it removes manifests untagged for 24h, with
their referrers, and the blobs nothing references
([ADR-014](../decisions/014-the-registry-collects-its-own-garbage.md)). Since
apps deploy by digest, a digest lives 24h after its tag moves: a pod of an
environment a failed deploy left behind may later fail to pull, and
redeploying the app fixes it. The node prunes its own image cache weekly
(`image-prune.timer`), which frees the node's disk, not the registry's.

```bash
regctl repo ls registry.internal.jterrazz.com
regctl tag ls registry.internal.jterrazz.com/<app>
```

## Adding things

Each has its own guide: [a service](add-a-service.md),
[an application](add-an-application.md), [a check](add-a-check.md),
[an MCP server](expose-an-mcp.md).

## Remove a public route

external-dns runs `upsert-only` ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)):
it publishes a public route's record and never deletes one, so a route
removed from a manifest's `exposes` or an application retired leaves its records behind, a
CNAME to the tunnel that answers 404. Delete them by hand in the zone, both
of them:

1. The CNAME `<host>`, proxied, targeting `tunnel.jterrazz.com`.
2. Its ownership TXT `_externaldns.cname.<host>`, whose content names
   `external-dns/owner=studio-infrastructure`.

Delete the TXT too: left alone, it keeps claiming the name, and a later route
on the same host is published over a record external-dns believes it owns.
