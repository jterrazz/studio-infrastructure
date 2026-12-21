# ADR-008: Storage on OrbStack spends fsyncs, not bytes

**Status:** Accepted
**Date:** 2026-08-23

## Context

When a program calls `fsync()`, it asks for its data to be safely on disk. In the
virtual machine, OrbStack honours that with a full barrier on the Mac
(`F_FULLFSYNC`, an APFS journal commit). macOS' own `fsync()` only reaches the
drive's cache.

The cost is therefore per fsync, not per byte. Sequential writes cost what they
weigh. An fsync costs about 135KB of SSD writes over virtiofs, the folder shared
with the Mac, and about 330KB on the machine's own disk (300 fsyncs wrote 99MB).
A store that writes 15MB a day can cost tens of gigabytes a day if it flushes
every 5 seconds. OrbStack has no setting for it; the symptom is tracked, open and
undiagnosed, in orbstack/orbstack#1332.

Two paths exist, with different levers:

- **virtiofs** holds every persistent volume: `/srv/studio/volumes`
  (`/var/lib/k8s-data` until 2026-12-16), a link into the Mac's home. The machine
  cannot suppress an fsync there.
- **The machine's disk**, `/dev/vdb`, btrfs, holds Kubernetes' SQLite database,
  containerd and `/var/log/pods`. An fsync there is a FLUSH sent to the virtual
  disk.

## Decision

Live data stays on the Mac, so it survives a rebuild, and each path cuts its
number of fsyncs with the lever it has.

- **Every persistent volume is declared in advance.** The `manual` StorageClass
  binds volumes under `/srv/studio/volumes`, at
  `services/<capability>/<service>/<volume>` or
  `applications/<app>/<environment>/<volume>`. The manifest chart writes each
  volume and its claim, of type `Directory`: a missing directory stops the pod
  instead of starting a store empty. Deleting a claim keeps the data.
- **On the machine's disk, FLUSHes are turned off.** Before k3s starts, at every
  boot, `virtio-blk-write-through.service` sets
  `queue/write_cache=write through` on `/dev/vd*`. 300 fsyncs went from 99MB to 0.
  The data still reaches the Mac's memory, so only a macOS panic or a power loss
  can lose the last seconds, as for any Mac application. OrbStack runs one Linux
  machine for everything, Docker included, so this applies to all of it. It does
  nothing for virtiofs (verified).
- **On virtiofs, each workload is tuned to flush less.**
  - VictoriaMetrics and VictoriaLogs flush every 60 seconds instead of 5
    (`-inmemoryDataFlushInterval`). Each flush writes a new directory. A clean
    stop still flushes; only a crash loses up to a minute.
  - VictoriaTraces flushes every 300 seconds. Each flush writes 32 to 74 files for
    a few KB, and losing its history is already accepted.
  - OpenPanel's Redis runs `--appendfsync no`. The default is one fsync a second,
    forever, for a job queue. A pod restart still replays its log.
- **Data worth nothing after a rebuild stays off virtiofs**: the log collector's
  offsets, and Grafana's volume, under `/var/lib/studio/volumes`, which Grafana
  writes continuously. A rebuild resets its logins, annotations and dashboard
  history. Everything that matters is a file in git.
- **No container changes file ownership at startup.** virtiofs shows every file
  as owned by its reader and ignores `chown`: a process with uid 1000 writes into
  a root directory of mode 700 (verified 2026-10-25). The former init containers
  walked 145,000 files at every start, for nothing.

## Consequences

- `make destroy CONFIRM=studio-infrastructure` keeps every volume but Grafana's.
- Moving the volumes onto the machine's disk would make their fsyncs free too, and
  lose the data with the machine. That choice stays open. It is a decision, not a
  tuning.
- For every new store on virtiofs, look at how often it calls fsync.
- `findmnt` on the link prints nothing. Run `readlink -f` first.

## Revisions

Revised 2026-12-16: the persistent root is `/srv/studio/volumes`, the node-local root `/var/lib/studio`, and every PV is of type `Directory`, rendered by the one manifest chart.

Revised 2026-10-25: ownership on the share is not enforced; the chown init containers went.

Written 2026-10-24 from the comments in `roles/node_base`,
`src/kubernetes/charts/cluster/templates/storage-class.yaml` and the Victoria, OpenPanel, Grafana
and collector values (commits 3a94b34, 61be749, 00c90a2) that this record
replaces.
