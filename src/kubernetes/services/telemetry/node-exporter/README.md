# node-exporter

The node's own metrics (CPU, memory, disk, network) and the files the host writes for
it: the backup's and the nightly export's last success.

## Why it is here

The machine is one node: its disk and memory are the estate's, and the freshness of
the backups is a fact only the host knows
([Operate](../../../../../docs/guides/operate.md#backups)).

## Boundaries

- It runs on the host network and reads the host's `/proc`, `/sys` and root, which
  `host-access` admits for its ServiceAccount alone
  ([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).
- No NetworkPolicy selects a host-network pod: the scrape dials the node's address, and
  it listens on that address only, never on every interface.
- Alerts about the node are rules of `host/` (the unit `platform`), not checks here.

## Not in code

- The textfile collector reads `/var/lib/node-exporter/textfile`, written by
  `roles/backup`'s scripts.

## Alerts

Check endpoint discovery on port 9100, the exporter process and textfile errors.
Confirm fresh node samples and both backup timestamps. A healthy exporter can
still serve an old textfile.
