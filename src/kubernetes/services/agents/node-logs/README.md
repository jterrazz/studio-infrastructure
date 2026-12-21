# node-logs

The reader of every pod's output. It follows the files Kubernetes writes under
`/var/log/pods` and sends each line to VictoriaLogs, so a unit's logs are kept
without a line of code in that unit.

## Why it is here

Reading other pods' files takes access to the machine: a host path, and root to
open it. The OpenTelemetry receiver, which every application may call, needs
neither. They used to be one process. They are two so that the one with access
to the machine listens to no application, and the one that does cannot touch
the machine ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

That is also what the `agents` capability is: the only two namespaces, this one
and `node-exporter`'s, where a pod may touch the host
([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).

## How it works

```mermaid
flowchart LR
  F["/var/log/pods"] --> R["node-logs"]
  K["Kubernetes API<br/>pod names and labels"] --> R
  R --> V[("victoria-logs")]
  R --- O[("read offsets,<br/>on the VM's disk")]
```

It adds each pod's identity, parses Traefik's access log and drops lines that
dump an environment.

## Boundaries

- Its two host paths are the logs, read-only, and the directory of its read
  offsets.
- It has no application port and no way out to the internet.
- One process at a time holds the offsets, so it stops before its successor
  starts.

## What can go wrong

- **Logs stop.** Look at the pod, then at `permission denied` in its own log,
  then at its access to VictoriaLogs. Keep the offsets: without them it reads
  every file again from the start.
- **A second node would lose its logs silently.** This is one Deployment for one
  node. It would have to become a DaemonSet first.

## Alerts

### exporting-logs

Why: every pod log passes here. Two rules of cli-proxy-api read logs and treat no data
as healthy, so silent log loss would hide a refused model credential.

Respond: grep the collector's logs for `permission denied` and export failures, then
check VictoriaLogs. Recovery is a recent line from the affected pod in the store.
