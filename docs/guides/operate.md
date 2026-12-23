# Operate

An alert arrived, or something is broken and nothing said so. Start from what you have.

| You have | Go to |
| --- | --- |
| **Every site down** | [Everything is down](everything-is-down.md) |
| A message | [An alert arrived](#an-alert-arrived) |
| A symptom, and no message | [Match the symptom](#match-the-symptom) |
| Lost data | [Back up and restore](back-up-and-restore.md) |
| Upkeep, with nothing broken | [Not an incident](#not-an-incident) |

## An alert arrived

**If the message has a runbook link, open it.** It gives the first step and what proves
recovery. Note when the failure began and the last known success.

Otherwise, find the alert by its name with `make -s generate VIEW=alerts`. If it is not
there, the sender tells you where to look:

| Sent by | About | Go to |
| --- | --- | --- |
| Better Stack | several sites | [Everything is down](everything-is-down.md) |
| Better Stack | one site | [One unit fails](#one-unit-fails) |
| Better Stack | a heartbeat | [A heartbeat was missed](#a-heartbeat-was-missed) |
| Studio | a unit | [One unit fails](#one-unit-fails) |
| Studio | `DatasourceError`, `DatasourceNoData` | [The telemetry itself fails](#the-telemetry-itself-fails) |
| Studio | a workflow | [A workflow failed](#a-workflow-failed) |

If one check is red and another green, believe the red one: they test different things.

### One unit fails

1. **Read its entry** in the unit's README, under Alerts.
2. **Open the unit in Studio OS**, a private dashboard. The failing `service`
   check is the symptom. A failing `detail` check is often the cause.
3. **Check that the result is fresh.** A check that vanished after a prober restart
   is not a healthy one.
4. **Call the unit yourself**, from inside the cluster, before you change anything.

If only its public address fails, look at the path of that site alone: its DNS record, its
route, its certificate.

### The telemetry itself fails

- **`DatasourceError`**: a query failed. Check that VictoriaMetrics or VictoriaLogs
  answers and that Grafana reaches it, then look at the rule.
- **`DatasourceNoData`**: a measure disappeared. Look at what produces it.
- **Rules did not follow a deploy**: compare the rules in Grafana with the files.
  Give the sidecar time to load them before you clean up anything.

### A workflow failed

Open the linked run and read the first failed job. A run that was skipped or
cancelled also matters if you expected a release.

If the Deploy job had passed before the failure, the new version is live. Look at the
platform before you rerun: nothing is rolled back automatically.

### A heartbeat was missed

A heartbeat is a sign of life we send to Better Stack. Its silence is the alert.

| Heartbeat | Expects | Look at, in order |
| --- | --- | --- |
| **Alerting** | a sign every 5 minutes, with 15 of grace | the prober, Grafana's rules, `studio-alerts`, the cluster's DNS, the bot's access to both Slack channels |
| **Infrastructure** | a sign every day, with 2 hours of grace | the last scheduled **Watch** run and its three jobs. Check that it ran at all |

While **Alerting** was silent, other messages may have been lost. Read the checks in
Studio OS as well.

A manual run of Watch resets **Infrastructure** only with `renew_heartbeat`. Use it
to replace a missed run, not to hide one.

### Silence only with an end

For planned work, create one silence in Grafana with:

- an end time;
- the narrowest filter that covers the work;
- the pull request's link as its comment.

There are no quiet hours. A silence without an end outlives its reason.

### Confirm recovery

Confirm it where the failure was seen:

- the Slack message turned green, with a reply in its thread;
- the check is green in Studio OS, with a fresh date;
- or Better Stack sent its recovery.

A green pipeline does not prove a publication: look at the newest public item. Then
record the impact, the fix and the evidence, without any credential.

## Reach the cluster

From the cluster's Mac, this always works. It needs neither the private network nor a
kubeconfig.

```bash
orb -m studio-infrastructure -u root kubectl get pod -A
ssh root@studio-infrastructure@orb        # a shell, through OrbStack
```

The rest of this page writes `kubectl` alone. On that Mac, put
`orb -m studio-infrastructure -u root` in front of it.

`make diff-live` and `tools/deliver/helmfile.sh` need more, on this Mac too: `KUBECONFIG` set
to a client file of your own, and the helm-diff plugin.

## Take the three readings

What the cluster says of itself, what a client sees, what a deploy would change.

```bash
kubectl get pod -A | grep -vE 'Running|Completed'
orb -m studio-infrastructure -u root \
  env KUBECONFIG=/etc/rancher/k3s/k3s.yaml helm list -A --failed
kubectl get certificate.cert-manager.io -A
make test VANTAGE=auto                            # the platform contract, from this Mac
make diff-live                                    # what the next platform deploy changes (tailnet)
./tools/deliver/helmfile.sh diff -l name=grafana   # one release
```

All is well when the two lists show only their header, no release has failed, every certificate is `Ready`, the tests pass and
the difference is empty.

## Match the symptom

### From outside

| Symptom | Likely cause | First step |
| --- | --- | --- |
| Public sites answer 530, the tailnet shows the node offline | the Mac or the virtual machine is down | [Everything is down](everything-is-down.md) |
| Public sites up, every tailnet client and CI refused | a broken `kube-system` policy or a masquerading tailscaled | [probe from a peer](#test-the-tailnet-path-from-a-peer) |
| Every private name breaks after a rebuild | the machine joined the tailnet as `studio-infrastructure-2` | [the identity collision](#tailscale-identity-collision) |
| The health page says `stale`, or gives no date | the prober has no fresh result | [read its last cycle](../../src/kubernetes/services/telemetry/health/README.md#what-can-go-wrong) |
| The tunnel is down | cloudflared lost its connections to Cloudflare | `kubectl logs -n networking-cloudflared deploy/cloudflared --tail=30` and look for `Registered` |
| A public host does not resolve | external-dns has not written its record | `kubectl logs -n networking-external-dns deploy/external-dns --tail=20` |
| A public host answers 404 from Cloudflare's tunnel | the route left its manifest, the record stayed | [remove the record](#remove-a-public-route) |

### Inside the cluster

| Symptom | Likely cause | First step |
| --- | --- | --- |
| One unit times out calling another | the two do not name each other, or the caller pins an older chart | compare `to` and `consumes` ([Connections](../../src/kubernetes/charts/manifest/README.md#connections)) |
| `ImagePullBackOff` everywhere | the node no longer resolves the registry to a `100.x` address | `getent hosts registry.internal.jterrazz.com ; tailscale status` on the node |
| One pod of an old environment cannot pull | its image was collected 24 h after its tag moved | redeploy the application ([garbage collection](#registry-garbage-collection)) |
| Pods get `EAI_AGAIN`, the node resolves fine | an upstream resolver refuses the cluster | [DNS on the node](#dns-on-the-node) |
| Certificates not Ready after k3s restarts | cert-manager lost the API | [restart its three deployments](#restart-cert-manager) |
| No pod logs in VictoriaLogs | the collector cannot read `/var/log/pods` | `kubectl logs -n agents-node-logs -l app.kubernetes.io/instance=node-logs` and grep `permission denied` |
| A release is skipped by every deploy | Helm left it `failed`; the next apply compares with the failed revision | [a failed release stays failed](#a-failed-release-stays-failed) |
| A release sits in `pending-upgrade` | a local deploy crossed one from CI | wait for CI, then `helmfile sync` that release ([Release](release.md#if-it-goes-wrong)) |
| An `InfisicalSecret` is `Ready` but its Secret is gone | the operator writes only when a value changes | [Rotate a credential](rotate-a-credential.md#a-deleted-managed-secret-does-not-come-back) |

### Restart cert-manager

```bash
kubectl rollout restart -n networking-cert-manager \
  deploy/cert-manager deploy/cert-manager-webhook deploy/cert-manager-cainjector
```

### Reading logs

In Grafana's Explore, choose VictoriaLogs. Its language is
[LogsQL](https://docs.victoriametrics.com/victorialogs/logsql/), not Loki's:

```text
{k8s.namespace.name="analytics-openpanel"}
{app="openpanel-api"} error
{app="openpanel-api"} | stats by (k8s.container.name) count()
```

Put `k8s.namespace.name`, `k8s.pod.name`, `k8s.container.name` or `app` inside the braces:
they narrow the search. Any other field only filters its result.

### A failed release stays failed

Helm compares the next deploy with the failed revision, finds no difference and skips it.
The deploy notices and stays red.

1. Read `helm history <release> -n <namespace>`.
2. Fix the cause.
3. From the Mac, on the commit that is deployed, run a sync, which does not compare:

   ```bash
   KUBECONFIG=<file> ./tools/deliver/helmfile.sh sync -l name=<release>
   ```

### Tailscale identity collision

A machine rebuilt while its old device is still in the tailnet joins as
`studio-infrastructure-2`. Every private name expects the first, so all of them break.

1. Read the machine's current address and name:

   ```bash
   orb -m studio-infrastructure -u root tailscale ip -4
   orb -m studio-infrastructure -u root tailscale status --json | jq -r .Self.DNSName
   ```

2. In the Tailscale console, find the device that has this address. Remove the other, and
   rename the right one `studio-infrastructure`.
3. From the Mac, run a full `make deploy`. The deploy made under the wrong name wrote it in
   two places: the private DNS records, and the certificate of the Kubernetes API, which CI
   checks. `LAYER=platform` repairs only the first.
4. Check that a private host resolves to the right address.

If the machine is only logged out after a reboot, `tailscale-autoauth.service` should log
it in. Read its journal.

### Test the tailnet path from a peer

The public path does not use the tailnet, so the sites can be up while every private client
is refused. Test from another device, never from the node itself: its own traffic does not
take that path ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).

```bash
curl -sk -H "Host: registry.internal.jterrazz.com" https://<tailnet-ip>/v2/        # 401
curl -sk -H "Host: grafana.internal.jterrazz.com" https://<tailnet-ip>/api/health  # 200
```

If they time out, look on the node:

- `tcpdump -i any 'tcp port 443 and net 100.64.0.0/10'` shows whether requests arrive;
- `iptables -t nat -L ts-postrouting` must show no `MASQUERADE`
  ([ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)).

## DNS on the node

The node has three resolvers, easy to confuse.

| Resolver | Used by | Note |
| --- | --- | --- |
| `0.250.250.200`, from OrbStack | nobody | it drops queries, so the role `node_resolved` removes it |
| `127.0.0.53`, systemd's | the node | what `/etc/resolv.conf` shows |
| `/etc/rancher/k3s/resolv.conf` | CoreDNS and every pod | written from `dns_upstreams` ([ADR-040](../decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)) |

```bash
orb -m studio-infrastructure -u root cat /etc/rancher/k3s/resolv.conf   # the upstreams, no search line
orb -m studio-infrastructure -u root resolvectl status eth0             # no "DNS Servers:" line
make test VANTAGE=node                                                  # each upstream answers
```

**Pods fail with `EAI_AGAIN` while the node resolves fine**: an upstream refuses the
cluster. The node hides it by switching to another; a pod does not. Quad9 has refused this
network since 24 November 2026, which is why the upstreams are 1.1.1.1 and 8.8.8.8. To see
each upstream's answers:

```bash
kubectl -n kube-system port-forward deploy/coredns 9153 &
curl -s localhost:9153/metrics | grep 'coredns_proxy_request_duration_seconds_count'
```

## Prove it

The cluster is back when [the three readings](#take-the-three-readings) are quiet and
`https://health.jterrazz.com/healthz` answers 200.

If a deploy caused it, [undo the deploy](release.md#undo-a-change). If the machine itself
is beyond repair, [repave the cluster](repave-the-cluster.md).

## Not an incident

Upkeep that a deploy does not do by itself.

### Objects that need a step before they move

| Change | What happens | Your step |
| --- | --- | --- |
| Delete a unit's folder | it stays installed | `helm uninstall` its releases. Its data stays on disk |
| Remove a namespace | it stays, with its claims | delete it by hand, after its data is safe |
| Change a deployment's selector, a volume's `hostPath.type` or a binding's `roleRef` | Kubernetes refuses | delete the object just before the deploy. For a deployment, that is an outage |
| Give Helm an object it did not create | Helm refuses | add the annotations `meta.helm.sh/release-name` and `meta.helm.sh/release-namespace`, and the label `app.kubernetes.io/managed-by=Helm` |
| Rename a unit without data | its release and namespace change | rename its Infisical folder too, and check its ServiceAccount before you remove the old release |

**Never delete `zot`, the image registry, to recreate it.** The pipeline logs in to the registry first, so it
could not deploy it back. If it is gone, run `make deploy LAYER=platform` from the Mac.

With `kubectl`, write the full type name, such as `certificate.cert-manager.io`: a short one
can mean another tool's.

### Remove a public route

external-dns never deletes a record, so that one bad render cannot empty a zone
([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)). When a
public host goes away, delete its two records in Cloudflare:

1. the `CNAME` of the host, which targets `tunnel.jterrazz.com`;
2. the `TXT` named `_externaldns.cname.<host>`, which contains
   `external-dns/owner=studio-infrastructure`. If it stays, external-dns believes it still
   owns the name.

### Registry garbage collection

The [registry](../../src/kubernetes/services/registry/zot/README.md) deletes an image 24
hours after it loses its last tag. A running application points at an exact digest, so its
image must keep a tag.

After each successful Verify, the shared pipeline keeps, in every environment, the current
image, the last two that were verified, and those of the revisions Kubernetes retains. If it
cannot see everything, it deletes nothing and warns. **Read those warnings, even on a green
run.**

A rollback is possible only if the registry still has the old image. Fetch it from there: a
copy in the node's cache proves nothing.

```bash
regctl repo ls registry.internal.jterrazz.com
regctl tag ls registry.internal.jterrazz.com/<app>
```

## CI runners

Private repositories run their jobs in virtual machines on the second Mac, the one that
also hosts the AI agents. The service starts at login, so after a reboot someone must sign
in, with the account that owns it.

**First, let the work continue.** In the blocked repository, set the Actions variable
`STUDIO_RUNNER` to `ubuntu-latest`. Cancel the jobs that have not started, and start
a fresh run: it reads the new value. A job that started keeps its machine: let a release finish.

**Then look at the service.** Restart it only when no machine is busy:

```bash
cd ~/.config/studio-ci-runner
service="gui/$(id -u)/com.jterrazz.studio-ci-runner"
launchctl print "$service" | grep 'state ='
tail events.log
launchctl kickstart -k "$service"
```

**If machines no longer boot, rebuild their image.** Keep the network filter and the seed
where they are. The GitHub App's key must be readable by its owner alone:

```bash
cd ~/.config/studio-ci-runner
launchctl bootout "gui/$(id -u)/com.jterrazz.studio-ci-runner"
(cd vm && ./rebuild && python3 probe.py)
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.jterrazz.studio-ci-runner.plist
```

Expect `PROVISIONED`, `READY`, then `TESTED`.

**Last, move the work back.** Set `STUDIO_RUNNER` to `studio-vm`, only in a private
repository the runner knows. Check that the next job has its own runner, and that the log
shows its disk removed.

How a job gets its machine, the monthly allowance and the exporter are in
[the host's README](../../src/kubernetes/host/README.md#ci-runners).

## Next

- [Everything is down](everything-is-down.md): the checks to run in order when no site answers.
- [Release](release.md): how a fix goes online, and how to undo it.
- [Add an alert](add-an-alert.md): be warned the next time.
