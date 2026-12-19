# TODO

The founder keeps k3s on the current GA release and defers machine
renames, B2 offsite backups, GitHub Pro and the extra SLO work. Keep
`signews-next` in service until the App Store replaces the build that uses it.

## Open

- **switch type-aware lint to tsrs-lint when oxc-project/tsgolint#1385 is fixed**.
  Run this parity check from package-typescript after installing the candidate.
  Both engines must rewrite lines 2 to 5 identically and leave lines 6 and 7
  unchanged. Repeat the consumer checks before switching.

  ```bash
  bin="$PWD/node_modules/.bin"
  (d=$(mktemp -d) && cd "$d" || exit 1
  trap 'rm -rf "$d"' EXIT
  echo '{"compilerOptions":{"strict":true}}' >tsconfig.json
  echo '{"plugins":["typescript"],"categories":{"correctness":"off"},"rules":{"typescript/prefer-optional-chain":"error"}}' >.oxlintrc.json
  printf '%s\n' 'declare const x: { flag: boolean, text: string, days: number[], n: number } | null, y: { broken: boolean } | undefined' 'export const a = x === null || !x.flag' 'export const b = y === undefined || !y.broken' \
    'export const c = x === null || !x.text.startsWith("sha256:")' 'export const d = x === null || !x.days.includes(2)' 'export const e = x && x.n' 'export const f = x !== null && x.n' >probe.ts
  for engine in tsgolint tsrs-lint; do
    cp probe.ts "$engine.ts"
    OXLINT_TSGOLINT_PATH="$bin/$engine" TSRS_FAST=0 "$bin/oxlint" --type-aware --fix "$engine.ts" || test "$?" = 1 || exit 1
  done
  diff -u tsgolint.ts tsrs-lint.ts)
  ```

- Permanent CI machine managed by spwn (Linux VM now, macOS VM later for iOS builds); replace the temporary VM on the agents' Mac

- **Investigate VictoriaLogs memory spikes.** The kernel killed the store
  at its 512 MiB limit on 18 December at 01:43 UTC. Compare query load,
  ingestion and compaction at the next spike before changing the budget.
  Check the restart count and recent log ingestion after any change.

- **Give Claude and other agents access to GitGuardian.** Today a finding
  waits on the founder, the only one who can open it. Allow agents to read
  and resolve incidents through the API or an MCP server behind the gateway.
  Verify the credential rotation for [PR #20](https://github.com/jterrazz/studio-infrastructure/pull/20)
  and resolve its incident as revoked without exposing the finding.
- **Protect the cluster from power cuts.** Plug the cluster Mac mini and
  the internet router into a UPS rated at about 700 VA. Connect the UPS
  to the Mac over USB, then configure macOS to shut down cleanly when the
  battery runs low and document the settings. The 15 December power cut
  put the Postgres and SQLite databases at risk.
- **The MCP gateway's inactive servers** (ADR-038): Kaneo, GitHub, Grafana and
  the `home` group's three Google servers wait on a credential the founder
  creates (`services/ai/agentgateway/upstream/inactive.yaml` says which, where
  and with what scope); each is then one pull request. signews-api declares its
  server from its own repository.
- **The prober lists MCP servers through the gateway.** The gateway admits its
  ServiceAccount for `tools/list` alone; the chart cannot mount a projected
  token for the configured audience yet, and the prober does not send one. Then a
  server behind a credential (`smoke: false`) is checked, and each
  server's check counts its prefixed tools in its group.
- **The operator can read the push account.** Its access to `studio-ci`
  covers `REGISTRY_PUSH_*` alongside the `REGISTRY_PULL_*` pair it needs.
  Separate their read permissions when the operator can be limited to the
  pull pair.
- **Finish the console clean-up.** Each step is the founder's and closes a
  credential that was superseded on 2026-12-18, not a new control
  ([Outside the repository](docs/concepts/outside.md)):
  - Cloudflare: delete the two user tokens the account tokens `studio-dns`
    and `studio-certificates` replaced.
  - GitHub: delete OpenKnowledge's former token, which read every
    repository.
  - Pulumi: delete the stacks and the project, or the account. The VM
    stopped using it on 2026-08-30 ([ADR-004](docs/decisions/004-one-orbstack-vm-is-the-only-target.md)).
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
- **Protect main and release tags.** The founder deferred rulesets and
  GitHub Pro on 2026-12-17. Require green checks and block deletion and
  force pushes on the public repositories. Review Pro for private callers.
- **`render-diff` compares `matchExpressions`**, and pairs a renamed object
  with its old name (today a rename reads as one removed, one added).

## Standing work

- **Separate the operator from `studio-host`.** The founder accepted the
  [shared identity](docs/concepts/security.md#what-the-gates-do-not-cover)
  on 2026-12-18. Revisit [PR 38](https://github.com/jterrazz/studio-infrastructure/pull/38)
  with Infisical Pro path roles or a second infrastructure project. Prove
  workload sync and registry pulls still work while the operator cannot
  read `/host` or the registry push account. Moving the age key out of
  Infisical in the offsite work below removes most of the risk.
- **Keep the age recovery key and an immutable copy offsite.** Deferred by
  the founder on 2026-12-17. Keep the key outside Infisical in the owner’s
  password manager with an offline copy. Upload encrypted nightly exports
  and an encrypted export of every Infisical folder to a private B2 bucket
  with 30 days of Object Lock. Use a write-only key on the uploader and a
  separate recovery credential. With the station server below, rebuild the
  full estate off the original Mac without Infisical or the original disk.
  Replay the verified deployment receipts, restore the data, compare counts
  and run both verification vantages. Alert on a missed copy or drill.
- **The restore drill runs by hand.** `make restore-test` needs
  `BACKUP_AGE_IDENTITY`, so nothing alerts when nobody ran it. Unblocked by a
  place that may hold the private key and run docker: the station server, or
  a second key the exports are also encrypted to, kept for the drill alone.
- **The cluster moves to a station server.** The owner's vision (accepted
  2026-11-20, its five recommendations on 2026-11-21): the machine is a
  Debian 13 server that station builds from its Machinefile on the Mac
  mini, and CI is the only deployer of what runs on it (`site.yml`, then
  `platform.yml`, as root over ssh across `tailscale0`). Secrets stay on the
  runner (ADR-015 kept); no GitOps, the VM never clones this repository, and
  `make deploy` from a Mac goes. The machine's half (base apt, UTC,
  unattended-upgrades, sshd hardening, the CI's public key, systemd-resolved,
  sysctls, the modprobe blacklist, Tailscale joined by a vault grant, a data
  disk) is station's: its lots S1 to S6 are in jterrazz/spwn's
  `machines/TODO.md`, "studio-infrastructure on a station server".
  - A rehearsal on 2026-11-20 deployed the whole stack from a CI stand-in
    onto a bare Debian 13 arm64 node with fake secrets: k3s Ready, 33
    releases, 8 of 8 PVs Bound, 5 of 6 host specs, a backup written; about
    2.6 GiB of working set (a lower bound), 12 GB of disk, a cold deploy in
    about 3 min plus pulls. It broke three times: k3s pins
    `/run/systemd/resolve/resolv.conf` (no pod starts without it), a
    `DirectoryOrCreate` volume on ext4 is `root 0755` (five stateful
    workloads crash-looped), and the guard's `eth0` and `192.168.139.1` are
    OrbStack's. Also: `/etc/modprobe.d` is absent on a bare trixie, nftables
    comes only as a Recommends of iptables, and `lookup('env','USER')` is
    the controller's user.
  - I0, the Machinefile: `machinefiles/studio-node.machine.yaml` extends
    station's `base-debian`, 16 CPU and 30 GB (the new Mac mini M5 Pro), a
    data disk at `/srv/data` with k3s's local-path at `/srv/data/k3s`, and
    the settings with this repository's values (the sysctls of
    `security/defaults`, upstreams 1.1.1.1 and 8.8.8.8, the CI key). Proof:
    a new host spec beside `specs/specs/node/sshd/` reading it and the
    node.
  - I1, the roles cut: `site.yml` loses `resolved` and `tailscale` (keeping
    `tailscale/tasks/facts.yml` where k3s, cluster and cloudflare read it),
    `base` shrinks to the CI's apt list plus nftables and the data link with
    a `mountpoint -q` check, `security` to the guard, and the site-scoped
    OAuth pair leaves `group_vars/all/deploy-secrets.yml`. Proof: `make check`, the
    k3d upgrade test (ADR-021), the Host contract.
  - I2, k3s asserts the resolver file before its install (break 1 becomes a
    red play, not a 515 s hang) and gains `RequiresMountsFor=/srv/data`.
  - I3, chart ownership, needed on the ext4 data disk (break 2): a root init
    container with CHOWN alone in the manifest chart, allowed by the enforced
    baseline (`k3s/templates/pod-security.yaml.j2`, whose
    "fix-permissions" note is stale), and the `cluster` role creating each
    platform PV's directory with its owner. Proof: helm unittest snapshots,
    the k3d upgrade test with the stateful pods Ready. HYPOTHESIS
    (2026-11-20): k3d's hostPath enforces ownership as ext4 did.
  - I4, Deploy runs `site.yml`; the hazard at `deploy.yaml:4-5` goes (the
    rehearsal saw an sshd restart mid-play kept by ControlPersist), with
    `make deploy`, `tools/deliver/deploy.sh` and `inventories/orbstack.yml`.
  - I5, the guard re-pointed: the interface and gateway come from
    `ansible_default_ipv4`, accepting `tailscale0` on 22, 80, 443 and 6443
    and the Mac mini's NAT gateway on 22 and 6443 alone; the guard spec
    reads them from the node.
  - I6, the OrbStack lines go: the Makefile's `orbctl` targets and
    `kubectl.ts`, `helmfile.sh`, `backup.sh`, the 198.19.0.0/16 network
    policy with its snapshots, `/mnt/mac` and `eth0` in the node alerts and
    dashboard, the skill, the README, and the write-through unit if
    station's fsync measure on the data disk says so (HYPOTHESIS,
    2026-11-20: tart pays OrbStack's tax).
  - I7, the ADRs, Proposed until the owner accepts: a new ADR (one
    station server is the only target, CI deploys all of it), superseding
    004 and 008; amendments to 006 (the guard's addresses from the default
    route, sshd's hardening the Machinefile's) and 015 (the OAuth pair
    leaves, the join is the machine's).
  - The cutover, by the owner on the new Mac mini, never with OrbStack and
    the server running together:
    - inventory `helm list -A` against the app repositories' deploys, take
      a final age backup and copy it off the Mac, `orbctl stop` (never
      delete), and rename the old device in Tailscale;
    - create the server, grant it the Tailscale key (one-off,
      pre-approved, `tag:cluster`, a day), run Deploy, then each app's
      deploy, and check Watch, `make test` and every PV Bound;
    - rollback: stop the server, `orbctl start`. Verify the replacement and its backups
      before retiring the OrbStack VM;
    - the old Mac mini is a test bench, its test server under
      its own name, never on 80, 443 or 6443.
  - HYPOTHESIS (2026-11-20): every app release is rebuilt by re-running its
    repository's deploy; settled by that inventory before the window. Open:
    the plan restored by mounting the same data folder; with a data disk,
    how today's data reaches it is not decided.
  - Starts with I0 once station's S1, S2 and S6 have landed; I1 to I7
    follow, then the cutover with all lots merged.
