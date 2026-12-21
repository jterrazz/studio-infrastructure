# node-logs

Reads what every pod prints and sends it to VictoriaLogs. A unit's logs are therefore kept
without a line of code in that unit.

It is a second copy of the
[OpenTelemetry Collector](../../telemetry/otel-collector/README.md), with another job.

## Why it is here

Reading other pods' files takes access to the machine: a host path, and root to
open it. Receiving data from applications needs neither.

One process used to do both. There are now two. The one that can touch the machine
listens to no application, and the one that listens cannot touch the machine
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

That is what the `agents` capability means. Its two namespaces, this one and
[node-exporter](../node-exporter/README.md)'s, are the only ones where a pod may touch
the host
([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).

## How it works

```mermaid
flowchart LR
  F["/var/log/pods"] --> R["node-logs"]
  A["/var/log/studio-audit"] --> R
  K["Kubernetes API<br/>pod names and labels"] --> R
  R --> V[("victoria-logs")]
  R --- O[("read offsets,<br/>on the VM's disk")]
```

It adds each pod's identity, splits Traefik's access log into fields, and drops the
lines where OpenPanel's dashboard prints its environment, secrets included. It also
forwards the node's filtered
[audit file](../../../host/README.md#host-admission-denied).

## Boundaries

- **It reads logs, and writes only its read offsets.** The offsets say how far it has
  read in each file.
- **It has no application port and no way out to the internet.**
- **One process at a time holds the offsets**, so it stops before its successor
  starts.

## What can go wrong

- **Logs stop.** Look at the pod, then at `permission denied` in its own log,
  then at its access to VictoriaLogs. Keep the offsets: without them it reads
  every file again from the start.
- **A second node would lose its logs silently.** This is one Deployment for one
  node. It would have to become a DaemonSet first.

## Alerts

### exporting-logs

Why: the pods' logs have stopped reaching the store. An incident could not be explained, and two rules of cli-proxy-api would stay quiet, so a refused model credential would go unseen.

Respond: search this pod's log for `permission denied` and export failures, then
check VictoriaLogs. Recovered when the store shows a recent line from the affected
pod.
