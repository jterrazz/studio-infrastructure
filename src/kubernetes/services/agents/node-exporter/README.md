# node-exporter

The node's own metrics (CPU, memory, disk, network) and the small files the host
writes for it: when the last snapshot and the last nightly export succeeded.
VictoriaMetrics scrapes it on the node's address, port 9100. Nobody opens it; the host
unit's rules and the `Node` dashboard read it.

## Why it is here

The estate is one machine, so its disk and memory are everyone's. A full disk corrupts
datastores, and the Mac's disk is the real cap behind every volume. The freshness of
the backups is a fact only the host knows, and a text file is the simplest way for a
shell script to publish a metric ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md),
[ADR-031](../../../../../docs/decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)).

## How it works

It runs on the host network and reads the host's `/proc`, `/sys` and root filesystem.
Its textfile collector reads `/var/lib/node-exporter/textfile`, where the backup role's
scripts write `studio_export.prom` and the snapshot's equivalent after each run.

```mermaid
flowchart LR
  N["node: /proc, /sys, disks"] --> E["node-exporter :9100"]
  B["studio-export and studio-snapshot<br/>systemd timers"] -->|"write .prom files"| F["textfile directory"]
  F --> E
  E -->|"scraped on the node address"| VM[("victoria-metrics")]
  VM --> R["host rules: disk, memory, backups"]
```

## Boundaries

- Host network, host PID and host paths are admitted for its ServiceAccount and the collector’s in `telemetry-victoria-metrics` by the
  `host-access` policy
  ([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).
- No NetworkPolicy selects a host-network pod. It listens on the node's address only,
  never on every interface.
- It mounts the textfile directory read-only: it publishes what the host wrote and
  cannot forge a backup's success.
- Alerts about the node are rules of the host unit, not checks here.

## What was rejected

- **Listening on every interface.** OrbStack publishes every wildcard listener on every
  interface of the Mac, so `listenOnAllInterfaces` is false
  ([ADR-006](../../../../../docs/decisions/006-the-host-has-no-public-inbound-path.md)).
- **A pushgateway for the backup scripts.** One more service to run, for two numbers a
  file carries.
- **Repeating the chart's filesystem filters.** Chart 6 keeps them in its default
  arguments and node-exporter refuses a flag given twice.

## What can go wrong

- **A healthy exporter serves an old file.** If a backup script stops running, its
  timestamp stops moving; the host rules judge its age, this unit only that the file
  parses.
- **A malformed text file** drops every metric of that file and raises
  `node_textfile_scrape_error`, so the backup rules see no data.
- **The Mac's disk and the VM's root are two different mounts.** Read them separately.

## Not in code

- The textfile directory is created and written by `roles/node_backup`.
- The scrape uses OrbStack's node address. Check the target when the
  [host changes](../../../../../docs/concepts/node.md#what-is-planned).

## Alerts

This unit owns no rule file; the node's rules are the host unit's.

### host-metrics-fresh

Why: disk, memory and backup rules all read this exporter. If its scrape is down those
rules have no data, and a filling disk would go unannounced.

Respond: check the exporter's pod and that port 9100 answers on the node address.
Recovery is fresh node samples and both backup timestamps present.

### textfile-readable

Why: explains missing backup metrics. A text file that does not parse removes the
snapshot and export timestamps the host rules read.

Respond: read the files under the textfile directory on the node and the journal of the
unit that wrote them.
