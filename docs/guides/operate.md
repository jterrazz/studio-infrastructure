# Operating

What to type when something is down: how to reach the cluster, which symptom
points at which cause, and the few objects that need a gesture by hand. The
larger procedures have their own guides, listed at the end of this page.

> **For:** whoever is in front of a broken or surprising cluster.
> **Before:** [Architecture](../concepts/architecture.md), [Node](../concepts/node.md).
> **Next:** [Respond to an alert](respond-to-an-alert.md), [Back up and restore](back-up-and-restore.md).

## When to use this

Something does not answer, a deploy went red, or an alert named a symptom and
you need the cause. If the alert has a runbook link, start there: each unit's
README owns its own failures. This page owns what belongs to no single unit:
access, the node, DNS, Helm and the registry.

## 1. Reach the cluster

There are three ways in, and the first always works from the cluster's Mac
because it needs neither the tailnet nor a kubeconfig.

```bash
orb -m studio-infrastructure -u root kubectl get pod -A   # from the Mac, always
ssh root@studio-infrastructure@orb                        # OrbStack's SSH proxy
```

The administrator credential stays on the node. CI uses short-lived OIDC.
For a local diff set `KUBECONFIG` to an independently provisioned client
file. Verify the pinned SSH host key against the node console after a
rebuild and refresh the public API CA in studio-actions before moving the
workflow pins. The `orb`The `orb` SSH alias lives in `~/.orbstack/ssh/config`, which
is why `src/ansible/inventories/orbstack.yml` passes that file explicitly.

## 2. Take the three readings

Before guessing, read what the cluster says of itself, then what the outside
sees, then what the next deploy would change.

```bash
kubectl get pod -A | grep -v Running ; helm list -A --failed
kubectl get certificate.cert-manager.io -A
make test VANTAGE=auto                                      # the platform contract, from this Mac
make diff-live                                       # what the next platform deploy changes (tailnet)
./tools/deliver/helmfile.sh diff -l name=grafana  # one release
```

`make test VANTAGE=auto` picks its vantage from the Mac's Tailscale: up, it probes the
private routes; down, it probes the public ones and the boundary
([Test](test.md#3-read-the-live-platform)).

## 3. Match the symptom

| Symptom | Likely cause | First gesture |
| --- | --- | --- |
| Public sites answer 530, the tailnet shows the node offline | the Mac or the VM is down (the power incident of 2026-12-15 was a hardware reset) | bring the Mac back; nothing in the cluster can report its own death, only a configured external monitor can ([Alerting](../concepts/alerting.md)) |
| Public sites up, every tailnet client and CI refused | a broken `kube-system` policy or a masquerading tailscaled | [probe from a peer](#test-the-tailnet-path-from-a-peer) |
| A public host does not resolve | external-dns has not written its record | `kubectl logs -n networking-external-dns deploy/external-dns --tail=20` |
| A public host answers 404 from Cloudflare's tunnel | the route left its manifest, the record stayed | [remove the record](#remove-a-public-route) |
| Certificates not Ready after k3s churn | cert-manager's webhook and cainjector lost the API | restart all three deployments (below) |
| The tunnel is down | cloudflared lost its edge connections | `kubectl logs -n networking-cloudflared deploy/cloudflared --tail=30` and look for `Registered` |
| Fleet-wide `ImagePullBackOff` | the node no longer resolves the registry to a `100.x` address | `getent hosts registry.internal.jterrazz.com ; tailscale status` on the node |
| One pod of an old environment cannot pull | its digest was collected 24 h after its tag moved | redeploy the application ([garbage collection](#registry-garbage-collection)) |
| Pods get `EAI_AGAIN`, the node resolves fine | an upstream resolver refuses the cluster | [DNS on the node](#dns-on-the-node) |
| No pod logs in VictoriaLogs | the collector cannot tail `/var/log/pods` | `kubectl logs -n agents-node-logs -l app.kubernetes.io/instance=node-logs` and grep `permission denied` |
| A release is skipped by every deploy | Helm left it `failed`; the next apply diffs against the failed revision | [a failed release stays failed](#a-failed-release-stays-failed) |
| A release sits in `pending-upgrade` | a local deploy crossed a CI Deploy | wait for CI, then `helmfile sync` that release ([Release](release.md#if-it-goes-wrong)) |
| Every private hostname breaks after a repave | the VM joined the tailnet as `studio-infrastructure-2` | [the identity collision](#tailscale-identity-collision) |
| An `InfisicalSecret` is `Ready` but its Secret is gone | the operator's ETag cache | [Rotate a credential](rotate-a-credential.md#a-deleted-managed-secret-does-not-come-back) |

```bash
kubectl rollout restart -n networking-cert-manager \
  deploy/cert-manager deploy/cert-manager-webhook deploy/cert-manager-cainjector
```

### Reading logs

Logs are queried in Grafana's VictoriaLogs datasource in
[LogsQL](https://docs.victoriametrics.com/victorialogs/logsql/), not LogQL:
`{k8s.namespace.name="analytics-openpanel"}`, `{app="openpanel-api"} error`,
`{app="openpanel-api"} | stats by (k8s.container.name) count()`. The stream
fields are `k8s.namespace.name`, `k8s.pod.name`, `k8s.container.name` and
`app`; every other attribute filters without narrowing the scan.

### A failed release stays failed

Helm keeps the failed revision as its reference, so the next apply finds no
difference and skips the release. The deploy refuses to end on one: each
helmfile pass finishes with `helm list --failed`
([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)).
Read `helm history <release> -n <namespace>`, fix the cause, then run
`helmfile sync -l name=<release>` on the node, which does not diff.

### Tailscale identity collision

A VM recreated without `tailscale logout` joins as `studio-infrastructure-2`.
The private wildcards point at the first name, so every private hostname
breaks. In the Tailscale admin console identify the replacement by
its current address. Verify which device is stale before retiring it,
restore the name `studio-infrastructure` on the replacement and compare
its address with the private DNS answers.

A node back **logged out** after a reboot logs itself in through
`tailscale-autoauth.service`; if it did not, read that unit's journal first.

### Test the tailnet path from a peer

cloudflared dials Traefik's ClusterIP, so the public sites stay up while the
tailnet path is broken. Probe from a peer, never from the node, whose own
traffic never crosses `tailscale0`
([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)):

```bash
curl -sk -H "Host: registry.internal.jterrazz.com" https://<tailnet-ip>/v2/        # 401
curl -sk -H "Host: grafana.internal.jterrazz.com" https://<tailnet-ip>/api/health  # 200
```

If peers time out, `tcpdump -i any 'tcp port 443 and net 100.64.0.0/10'` on
the node shows the SYNs arriving on `tailscale0`, and `iptables -t nat -L
ts-postrouting` must list no MASQUERADE (`--snat-subnet-routes=false`,
[ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)).

## DNS on the node

Three resolvers exist on the node, and confusing them cost a day on
2026-12-15, when roughly one notification in three failed.

- **OrbStack's DHCP resolver** (`0.250.250.200`) drops queries; the `resolved`
  role removes it ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).
- **The node's own stub** is systemd-resolved: `/etc/resolv.conf` always
  shows `127.0.0.53`.
- **The cluster's file** is `/etc/rancher/k3s/resolv.conf`, which the `k3s`
  role renders from `dns_upstreams` with no search domain; kubelet hands it to
  CoreDNS and every pod
  ([ADR-040](../decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)).

```bash
orb -m studio-infrastructure -u root cat /etc/rancher/k3s/resolv.conf   # dns_upstreams, no search line
orb -m studio-infrastructure -u root resolvectl status eth0             # no "DNS Servers:" line
make test VANTAGE=node                                                          # each upstream and CoreDNS answer
```

A pod's `EAI_AGAIN` that the node does not see is an upstream refusing the
cluster's network: CoreDNS passes the `REFUSED` on, musl retries it into
`EAI_AGAIN`, while systemd-resolved on the node silently switches server.
Quad9 has refused this network since 2026-11-24, which is why the upstreams
are 1.1.1.1 and 8.8.8.8, and why a host spec proves each one answers. CoreDNS
counts the answers per upstream, without its log plugin:

```bash
kubectl -n kube-system port-forward deploy/coredns 9153 &
curl -s localhost:9153/metrics | grep 'coredns_proxy_request_duration_seconds_count'   # rcode per `to`
```

## Objects that need a gesture before they move

Helm and Kubernetes refuse some changes on purpose. Each of these is a place
where a deploy alone does not do what the diff suggests.

- **Use fully qualified CRD names** with kubectl: `certificate.cert-manager.io`,
  `ingressroute.traefik.io`. A short name can resolve to another group.
- **The cluster's own objects are a release** (`charts/cluster`): a file
  removed is an object removed on the next deploy. A namespace is the
  exception: `helm.sh/resource-policy: keep` leaves it standing with the
  claims it holds, so delete one by hand.
- **A unit whose folder is deleted stays installed**, since the helmfile no
  longer renders it. `helm uninstall` its releases by hand; its volumes are
  `Retain`, always, so the data stays on the node.
- **Helm adopts an existing object** only with the annotations
  `meta.helm.sh/release-name` and `meta.helm.sh/release-namespace` and the
  label `app.kubernetes.io/managed-by=Helm`.
- **Immutable fields mean delete and recreate**: a Deployment selector, a
  PersistentVolume's `hostPath.type` and `nodeAffinity`, a binding's
  `roleRef`. Delete the object right before the deploy; for a Deployment that
  is an outage of that workload, for a volume the directory stays.
- **Never delete `zot` that way**: the Deploy workflow logs in to the
  registry first, so a registry that is gone cannot be redeployed by CI.
  Recreate it with `make deploy LAYER=platform` from the Mac.
- **Renaming a stateless unit** changes its release: rename the Infisical
  folder to the derived path, transfer ownership of any object that keeps its
  name, and for a ServiceAccount verify its UID before removing the old
  release. Check both MCP clients after a change to the gateway.

## Registry garbage collection

Zot collects on its own: every 6 h it removes manifests untagged for 24 h,
with their referrers, and the blobs nothing references
([ADR-014](../decisions/014-the-registry-collects-its-own-garbage.md)).
Deployments select a digest. A successful Verify also records an environment
tag for the run and attempt. The shared workflow keeps the last two verified
references per environment, the current Deployment and all retained ReplicaSets.
It checks every environment of the repository, even when only staging ships.
A new build can otherwise displace the last working production image.

If any inventory is incomplete the job skips deletion and warns. A failed
delete reports how many manifests were already removed. Check Verify warnings
even on a green run. Confirm both the current and previous verified digests
by fetching their manifests and layers with an empty cache. A Helm revision
or a warm node alone cannot establish that the image is retrievable.

The node clears its local image cache weekly with `image-prune.timer`.
That operation leaves the registry intact.

```bash
regctl repo ls registry.internal.jterrazz.com
regctl tag ls registry.internal.jterrazz.com/<app>
```

## Remove a public route

external-dns runs `upsert-only`
([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)):
it publishes a public route's record and never deletes one. The reason is
safety: a controller that deletes records can empty a zone on one bad render.
The price is a gesture when a route leaves a manifest or an application is
retired: its records stay, a CNAME to the tunnel that answers 404. Delete
both by hand in the Cloudflare zone:

1. The CNAME `<host>`, proxied, targeting `tunnel.jterrazz.com`.
2. Its ownership TXT `_externaldns.cname.<host>`, whose content names
   `external-dns/owner=studio-infrastructure`.

Delete the TXT too: left alone, it keeps claiming the name, and a later route
on the same host is published over a record external-dns believes it owns.

## CI runners

On the agents' Mac, sign in as the account that owns the LaunchAgent.
It starts at login after a reboot. In the affected repository, open
Actions and check which jobs are queued and which have started.

1. For hosted recovery, set the Actions repository variable
   `STUDIO_RUNNER` to `ubuntu-latest`. It applies to new runs. Cancel
   only an unstarted check and start a fresh run. Let an active release
   finish on its current runners before maintenance.
2. Check the service and its event log. If jobs need the old labels,
   restore service first. Wait until no VM is busy before a restart.

```bash
cd ~/.config/studio-ci-runner
service="gui/$(id -u)/com.jterrazz.studio-ci-runner"
launchctl print "$service" | grep 'state ='
tail events.log
launchctl kickstart -k "$service"
```

3. To rebuild the guest from the retained image and seed, unload the
   idle service. Check the [App](../concepts/outside.md#github-app) key has mode 600 without reading
   it. Keep the network filter and the seed beside the disk.

```bash
cd ~/.config/studio-ci-runner
test "$(stat -f %Lp app.pem)" = 600
launchctl bootout "gui/$(id -u)/com.jterrazz.studio-ci-runner"
(cd vm && ./rebuild && python3 probe.py)
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.jterrazz.studio-ci-runner.plist
```

4. Expect `PROVISIONED`, then `READY` and `TESTED`. Restore
   `STUDIO_RUNNER` to `studio-vm` only for a registered private app.
   Check the next pull request and release in Actions. Each job must
   show its own runner name and a matching disk removal in the log.

## Prove it

The cluster is back when the three readings of step 2 are quiet and the
public verdict agrees:

```bash
helm list -A --failed                               # empty
make test VANTAGE=auto                                          # green
curl -s -o /dev/null -w '%{http_code}\n' https://health.jterrazz.com/healthz   # 200
```

## If it goes wrong

| Need | Guide |
| --- | --- |
| Data is lost or doubtful | [Back up and restore](back-up-and-restore.md) |
| The VM itself must be rebuilt | [Repave the cluster](repave-the-cluster.md) |
| A credential leaked or expired | [Rotate a credential](rotate-a-credential.md) |
| A deploy must be rolled back | [Release](release.md#if-it-goes-wrong) |
| An alert is firing | [Respond to an alert](respond-to-an-alert.md) |
