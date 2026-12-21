# node-exporter

Measures the machine itself: processor, memory, disks and network. It also publishes what only
the node knows, such as the date of the last successful backup.

Nobody opens it. The rules of [host](../../../host/README.md) and the `Node` dashboard read it
([upstream](https://github.com/prometheus/node_exporter)).

## Why it is here

The whole estate shares one machine. If its disk fills up, databases are corrupted, and the
Mac's disk is the real limit behind every volume. Someone must be told early.

Backups run on the node, not in a pod. The simplest way for their scripts to publish a measure
is to write a small file, which this exporter reads
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md),
[ADR-031](../../../../../docs/decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)).

## How it works

```mermaid
flowchart LR
  N["/proc, /sys, disks"] --> E["node-exporter<br/>port 9100"]
  B["studio-export, studio-snapshot<br/>timers on the node"] -->|"write .prom files"| F["textfile directory"]
  F --> E
  E --> VM[("victoria-metrics")]
  VM --> R["rules of host"]
```

It runs on the node's own network and reads the node's files. The scripts write in
`/var/lib/node-exporter/textfile` after each run.

## Boundaries

- **It may touch the machine, by exception.** The `host-access` policy admits two service
  accounts, this one and [node-logs](../node-logs/README.md)
  ([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).
- **No NetworkPolicy protects it**, because it is on the node's network. It listens on the
  node's address only.
- **It cannot fake a backup.** It reads the scripts' files and cannot write them.
- **It judges nothing about the node.** The rules of host do.

## What was rejected

- **Listening on every interface.** OrbStack would publish the port on every interface of the
  Mac
  ([ADR-006](../../../../../docs/decisions/006-the-host-has-no-public-inbound-path.md)).
- **A Pushgateway for the backup scripts.** One more service to run, for a few numbers that a
  file can carry.
- **Repeating the chart's disk filters in our settings.** The program refuses an option given
  twice.

## What can go wrong

- **A healthy exporter can serve an old file.** If a backup script stops running, its date
  stops moving. The rules of host judge that age. The check here only proves that the file can
  be read.
- **A malformed file removes all its measures.** The backup rules then report "no data".
- **Two disks are easy to confuse.** The VM's is `/`, the Mac's is `/mnt/mac`.

## Not in code

- **The `node_backup` role** creates the textfile directory, and its scripts write there.
- **The address comes from OrbStack.** Check the target if the
  [host changes](../../../../ansible/README.md#what-this-position-costs).

## Alerts

### host-metrics-fresh

Why: the machine is no longer measured. A disk could fill up, or backups could stop, and no rule would have the data to say so.

Respond: check the exporter's pod, then that port 9100 answers on the node's address. Recovered
when new measures arrive and both backup dates are present.

### textfile-readable

Why: a file written by the node cannot be read, so its measures are gone. The dates of the backups may be missing, and nobody would see them stop.

Respond: read the files in `/var/lib/node-exporter/textfile` on the node, then the journal of
the unit that wrote the bad one. Recovered when both backup dates are back.
