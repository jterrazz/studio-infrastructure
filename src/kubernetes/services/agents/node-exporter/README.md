# node-exporter

Measures the machine itself: processor, memory, disks and network. It also passes on what only the machine
knows, such as the date of the last good backup
([upstream](https://github.com/prometheus/node_exporter)).

## Why it is here

Everything shares one machine. If its disk fills up, databases are damaged, so someone must be told early.
The rules that do it belong to the [host](../../../host/README.md), and they read this exporter.

## How it works

```text
 the machine      backup scripts
      │                 │ a small file
      └── node-exporter ┘
               │ every minute
        VictoriaMetrics
               │
        the host's rules
```

Backups run on the machine, not in a pod. After each run, the script writes its result to a small file, and
the exporter publishes it. That avoids running one more service for a few numbers
([ADR-031](../../../../../docs/decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)).

## Its limits

- **It may touch the machine, by exception.** Only this tool and [node-logs](../node-logs/README.md) can
  ([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).
- **It listens on the machine's own address only.** On every interface, OrbStack would publish it on the Mac
  too. The cluster's network rules do not apply to it.
- **It cannot fake a backup.** It reads the scripts' files and cannot write them.

## What can go wrong

- **A healthy exporter can serve an old file.** If a backup script stops running, its date stops moving. The
  host's rules judge that age. The check here proves only that the file can be read.
- **A malformed file removes all its measures.** The backup rules then report "no data".
- **Two disks are easy to confuse.** `/` is the virtual machine's. `/mnt/mac` is the Mac's, the real limit
  behind every volume.
- **The machine's address comes from OrbStack.** If that changes, check that it is still being read
  ([what this position costs](../../../../../ansible/README.md#what-this-position-costs)).
- **It refuses an option given twice.** The chart already sets the disk filters: do not repeat them.

## Alerts

### host-metrics-fresh

Why: the machine is no longer measured. A disk could fill up, or backups could stop, and no rule would have the data to say so.

Respond: check the exporter's pod, then that port 9100 answers on the node's address. Recovered
when new measures arrive and both backup dates are present.

### textfile-readable

Why: a file written by the node cannot be read, so its measures are gone. The dates of the backups may be missing, and nobody would see them stop.

Respond: read the files in `/var/lib/node-exporter/textfile` on the node, then the journal of
the unit that wrote the bad one. Recovered when both backup dates are back.
