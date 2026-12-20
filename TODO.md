# TODO

The founder keeps k3s on the current GA release and defers machine
renames, B2 offsite backups, GitHub Pro and the extra SLO work. Keep
`signews-next` in service until the App Store replaces the build that uses it.

## Open

- **Move CI to a permanent machine provisioned by Spwn.** First prove the
  Linux runner contract and the cleanup of each guest. Rehearse iOS builds
  on macOS separately. Keep the agents' Mac in service until then.

- **Watch VictoriaLogs at its current limit.** The node killed the process
  at 01:43 UTC on 18 December. Around the restart the measured query rate
  rose from 104 to about 5,630 rows read per second. Ingestion stayed
  between 10 and 23 KiB/s. No active merge appeared at the one-minute
  sample points. Those samples cannot establish the cause. Keep 512 MiB
  and capture query concurrency, compaction and peak resident memory at
  finer resolution if it recurs. Verify restarts and ingestion after any
  change.

- **Enable dependency security alerts across the studio.** Inventory the
  repositories covered by Dependabot or Renovate, enable alerts where
  coverage is missing and verify that each alert reaches a maintainer.

- **Recheck `prefer-optional-chain` in tsrs-lint.** The shared checker
  already uses tsrs-lint. When a tsrs release includes the equivalent of
  [tsgolint #1560](https://github.com/oxc-project/tsgolint/pull/1560),
  rerun the optional boolean cases from
  [#1385](https://github.com/oxc-project/tsgolint/issues/1385) with the
  pinned checker. Check both diagnostics and fixes before updating tests.

- **Capture the cause if tailnet TLS checks fail again.** The first
  [attempt](https://github.com/jterrazz/studio-infrastructure/actions/runs/50561345354/attempts/1)
  returned no TLS result for all 12 private hosts. The rerun passed at
  the same commit. Before retrying, record the runner time, DNS results,
  tailnet connectivity and TLS handshake errors. Compare with a second
  tailnet client to isolate the failing step. The cause remains unknown.

- **Protect the cluster from power cuts.** Plug the cluster Mac mini and
  the internet router into a UPS rated at about 700 VA. Connect the UPS
  to the Mac over USB, then configure macOS to shut down cleanly when the
  battery runs low and document the settings. The 15 December power cut
  put the Postgres and SQLite databases at risk.
- **The MCP gateway's inactive servers** (ADR-038): GitHub, Grafana and
  the `home` group's three Google servers wait on a credential the founder
  creates (`src/kubernetes/services/ai/agentgateway/upstream/inactive.yaml` says which, where
  and with what scope); each is then one pull request. signews-api declares its
  server from its own repository.
- **Decide whether to compare the [redacted tailnet policy](src/kubernetes/policy/tailscale.json)
  with the console automatically.** The founder applies changes by hand.
- **Checks that wait on code elsewhere**, not written as checks until then:
  cloudflared, external-dns, Infisical and agentgateway (their `/metrics`
  scraped), OpenPanel's queue depth (openpanel-worker metrics) and
  disk used per hostPath volume (nothing offers it).
- **Each machine carries its role's name.** The founder deferred the rename
  until further notice. The cluster Mac `jterrazz-mac-mini` (`cluster-host`)
  becomes `studio-nucleus`. The agents Mac `jterrazz-mac-mini-new`
  (`agent-mac`) becomes `studio-vm-linux`, a role a VM will take over.
  Infrastructure uses the same IPs throughout. Leave `jterrazz-relay` alone.
  In the Tailscale admin console, uncheck the auto-generated name and rename
  each Mac. On each Mac, use `scutil --set` for `ComputerName`, `LocalHostName`
  and `HostName`. Replace `agent-mac` with `studio-vm-linux` in the tailnet
  policy and its tests, then rename the Paperclip environment
  from `agent-mac` to `studio-vm-linux`. Update this repository and the agent memory files with the actual names.
- **Review release tag protection** and Pro for private callers.
- **`render-diff` pairs** a renamed object
  with its old name (today a rename reads as one removed, one added).

## Standing work

- **Separate the operator from `studio-host`.** The founder accepted the
  [shared identity](docs/concepts/security.md#what-the-gates-do-not-cover)
  on 2026-12-18. Revisit [PR 38](https://github.com/jterrazz/studio-infrastructure/pull/38)
  with Infisical Pro path roles or a second infrastructure project. Prove
  workload sync and registry pulls still work while the operator cannot
  read `/host` or the registry push account. Moving the age key out of
  Infisical in the offsite work below removes most of the risk.
- **Recover without the original disk or vault.** Deferred on 2026-12-19.
  Prove access to the age identity outside Infisical with an offline
  recovery copy. Decide immutable storage separately. Test the proposed
  30-day Object Lock with distinct upload and recovery keys. Alert on missed
  uploads and drills.

  On another machine with an empty registry, restore encrypted exports, the encrypted vault export and
  verified receipts without contacting the source Mac or original vault.
  Verify Zot and the digest of the manifest Helm chart at 7.0.0, or prove
  every caller has adopted a tested replacement. Rebuild and pull the
  pinned OpenKnowledge image. Restore Grafana separately and both
  Paperclip stores from one stamp. Reconcile all
  counts and investigate every difference. Verify all nine application
  instances by SHA and digest and run both public and private probes.
  Record elapsed recovery time and the last recovered write. Keep original
  exports until the drill passes and their removal is approved.
- **Rehearse the move to a Spwn-managed server.** The November design
  called the machine builder Station. Spwn now owns the engine and Studio
  Fleet owns the Machinefiles. OrbStack remains the live target. The
  November rehearsal ran on bare Debian with synthetic credentials and
  did not test a live cutover.

  1. Prove a Debian 13 arm64 Machinefile with a dedicated data disk on
     the replacement Mac. Verify the resolver, time, unattended updates,
     kernel settings, SSH hardening, CI key and a one-time tailnet join.
     Rehearse the host play without a cluster credential on disk. Keep
     short-lived CI access and machine enrollment separate.
  2. Require the data mount and resolver before k3s starts. Verify volume
     ownership on ext4 with the workload user, including fresh volumes.
     Exercise platform and application permissions in the upgrade test.
     Discover the interface and gateway from the default route. Test the
     firewall from the tailnet, the gateway and an untrusted source.
  3. Prove CI can run the host and platform plays over SSH across a
     daemon restart. Measure fsync on the replacement disk before changing
     durability settings. Recheck storage paths, network policies, firewall,
     node alerts, dashboards, backups, runner access and all host specs.
     Propose replacements for ADRs 004 and 008 and updates to 006 and 015.
  4. With the owner, inventory every release, preserve receipts and a
     final encrypted backup off the Mac, and prove the data transfer.
     Stop the old target before starting its replacement. Check Watch,
     every bound volume, restore counts, application digests and probes.
     On failure stop the replacement before restarting OrbStack.
     Keep the old VM until the new backup passes a restore drill.
