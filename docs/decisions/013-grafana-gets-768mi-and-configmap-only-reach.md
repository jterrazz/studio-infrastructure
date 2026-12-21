# ADR-013: Grafana gets 768Mi, sized sidecars, and ConfigMap-only reach

**Status:** Accepted
**Date:** 2026-09-19

## Context

Grafana kept falling into the same spiral: pinned at its CPU cap, `/api/health`
answering 503, SQLite logging `context deadline exceeded`. In July 2026 it was
diagnosed as a SQLite lock bug. It never was.

Measured inside a spiral, 98% of the CPU time was the kernel's, with 549 million
file pages reloaded and 12.8 million hits on the memory limit, while Grafana
itself used 5% of one core. Grafana 13 holds about 320Mi of its own memory. Under
a 384Mi limit, that left about 60Mi for the pages of `grafana.db` and its search
index. Each periodic rebuild of the index hit the limit, and the kernel burned the
whole CPU quota reclaiming memory.

Two related facts came out of the same work:

- **SQLite's write-ahead log (WAL) does not fix the spiral.** Grafana's default is
  `wal = false`, and WAL is a property of the database file, switched offline,
  which Grafana's SQLite driver then honours (grafana/grafana#127893). The setting
  still matters: removed on 2026-10-25, the new pod failed its migration check on
  `SQLITE_BUSY` behind the running one, and the release failed. So it stays.
- **The chart let Grafana read every Secret.** Its ClusterRole granted reads on
  ConfigMaps and Secrets in every namespace, and the token was mounted in the
  Grafana container too. Anyone able to run code in Grafana could read every
  Secret in the cluster (audit of 2026-10-24: `can-i list secrets -A` answered
  yes).

## Decision

Grafana gets a memory limit of 768Mi, its sidecars get a size of their own, and
nothing in it can read a Secret through the API.

- **The memory limit is 768Mi.** Below about 512Mi the spiral returns. The CPU
  cap stays, to contain a repeat: it would degrade Grafana, not the node.
- **WAL is hygiene, applied by hand.** It means fewer fsyncs, and readers that do
  not block the writer. A new `grafana.db`, after a rebuild, needs it again:

  ```bash
  kubectl scale deploy grafana -n telemetry-grafana --replicas=0
  sqlite3 /var/lib/studio/volumes/services/telemetry/grafana/data/grafana.db "PRAGMA journal_mode=WAL;"
  kubectl scale deploy grafana -n telemetry-grafana --replicas=1
  ```

- **One `resources` block sizes all five sidecars**, `.Values.sidecar.resources`;
  the chart allows no other. Without a size, they are the first pods evicted, and
  nobody sees it: dashboards and rules stop updating while Grafana stays green.
- **The sidecars read ConfigMaps only**, through a narrower ClusterRole written
  here; the chart renders none. Left on its default, `both`, a sidecar lists
  Secrets cluster-wide and gets a 403 on every loop.
- **Grafana needs no right on Secrets.** The kubelet mounts the relay's
  configuration from `grafana-secrets`, which also holds the administrator
  credentials. It is a subPath mount, so a new contact policy applies at the next
  pod restart.
- **`revisionHistoryLimit` is 3**, not 10. Ten ReplicaSets per Deployment are ten
  objects in an API server backed by SQLite, for a rollback nobody performs. The
  collector uses the same value for the same reason.

## Consequences

- Grafana costs twice the memory it did. Shrinking it reopens the spiral; it is
  not a right-sizing.
- A binding's `roleRef` cannot change. Renaming the ClusterRole means deleting
  `grafana-clusterrolebinding` first, or the upgrade fails, as on 2026-10-24. The
  upgrade test now catches that kind of failure before the real cluster.
- Grafana installs the VictoriaLogs plugin at every start, so it keeps egress to
  grafana.com.

## Revisions

Revised 2026-12-18 for the Grafana namespace and the relay contact point.

Written 2026-10-24 from the comments in `src/kubernetes/services/grafana/`
(commit d91f722 for the memory limit, a43327c for the RBAC) that this record
replaces.
