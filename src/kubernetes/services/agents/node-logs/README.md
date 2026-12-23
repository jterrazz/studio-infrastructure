# node-logs

Reads what every pod prints and sends it to [VictoriaLogs](../../telemetry/victoria-logs/README.md). A unit's
logs are kept without a line of code in that unit.

## Why it is here

Reading other pods' files takes rights on the machine. Receiving data from applications takes none. One
process used to do both. Now there are two: the one that can touch the machine listens to nobody, and the one
that listens, the [collector](../../telemetry/otel-collector/README.md), cannot touch the machine
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

That is what the `agents` folder means: the two programs allowed to touch the machine, this one and
[node-exporter](../node-exporter/README.md)
([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).
They are not AI agents.

## How it works

It runs the same program as the collector, with other settings. For each line, it:

1. reads it from `/var/log/pods`;
2. adds the pod's name, namespace and container;
3. splits Traefik's web requests into fields, so that they can be filtered;
4. drops lines known to carry sensitive settings;
5. sends the rest to VictoriaLogs.

It also forwards the machine's filtered
[audit file](../../../host/README.md#host-admission-denied), and remembers how far it has read, so a restart
continues where it stopped.

## Its limits

- **It reads logs, and writes only its own bookmarks.**
- **It accepts no data from applications and has no way out to the internet.**
- **Only one copy runs at a time**, because two cannot share the bookmarks. The old one stops before the new
  one starts.

## What can go wrong

- **Logs stop.** Look at the pod, then at `permission denied` in its own log, then at its access to
  VictoriaLogs. Keep the bookmarks in `/var/lib/studio/otelcol`: without them it reads every file again from
  the start.
- **A second machine would lose its logs silently.** This is one copy for one machine. It would first have to
  become a DaemonSet, which runs one copy on each.

## Alerts

### exporting-logs

Why: the pods' logs have stopped reaching the store. An incident could not be explained, and two rules of cli-proxy-api would stay quiet, so a refused model credential would go unseen.

Respond: search this pod's log for `permission denied` and export failures, then
check VictoriaLogs. Recovered when the store shows a recent line from the affected
pod.
