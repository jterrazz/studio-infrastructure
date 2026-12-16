# TODO

Work deliberately left for later. Each line says what unblocks it.

## Open

- **Retired names** (the gateways' rename, 2026-12-15), each removed in one
  pull request once its condition holds, never on a date alone:
  - the routes `cli-proxy-api-retired-intelligence` (`intelligence.internal`) and
    `agentgateway-retired-agentgateway` (`agentgateway.internal`), once Host >
    Ingress, Retired hosts, counts no request on them for 7 days in a row, counted
    from the deploy that moved `web` to the new hosts;
  - the capability `intelligence` and `STUDIO_INTELLIGENCE_BASE_URL` (a
    `charts/manifest` bump), once every application consumes `gateway-ai`,
    reads `GATEWAY_AI_BASE_URL` and is deployed with the chart that injects it;
  - the token audience `mcp-gateway` in `upstream/config.yaml`, once every
    client token is minted for `gateway-mcp` (the namespace move re-mints them).
- **The MCP gateway's inactive servers** (ADR-038): Plan, GitHub, Grafana and
  the `home` group's three Google servers wait on a credential the founder
  creates (`services/ai/agentgateway/upstream/inactive.yaml` says which, where
  and with what scope); each is then one pull request. signews-api declares its
  server from its own repository.
- **The prober lists MCP servers through the gateway.** The gateway admits its
  ServiceAccount for `tools/list` alone; the chart cannot mount a projected
  token of audience `gateway-mcp` yet, and the prober does not send one. Then a
  server behind a credential (Plan, `smoke: false`) is checked, and each
  server's check counts its prefixed tools in its group.
- **The operator can read the push account.** Its access to `studio-ci`
  covers `REGISTRY_PUSH_*` alongside the `REGISTRY_PULL_*` pair it needs.
  Separate their read permissions when the operator can be limited to the
  pull pair. After one release, retire `DOCKER_REGISTRY_*` and both readers'
  fallbacks once the founder has verified the copies.
- **The secrets table's last remains go with the next `charts/manifest`
  version**: every folder moved (ADR-036) and the tree no longer has the
  table, but the published chart still reads its own empty copy. A packaged
  file changes, so it rides with the next bump. In
  `src/kubernetes/charts/manifest/`: delete
  `files/secrets-path-overrides.yaml`; in `templates/_unit.tpl` the
  `$overrides` lookup, `$overridden` and `secretsOverridden`; in
  `templates/secrets.yaml` the `$unit.secretsOverridden` term; in
  `values.yaml` and `values.schema.json` `context.secretsPathOverrides`; the
  two table cases of `src/kubernetes/charts/manifest/tests/secrets_test.yaml`.
  Then studio-actions' `written-context` fixture names another `context` key.
- **jterrazz-web's server analytics**: its server reads
  `OPENPANEL_CLIENT_SECRET`, but its manifest declares no secret and its keys
  sit in the Infisical folder `/jterrazz-web`, outside the tree; they move to
  `/applications/jterrazz-web` with the manifest line, in that repository.
- **`v1-http`** (charts/manifest, next major) once Grafana's contact point
  dials studio-alerts on its pod port and no application is named on port 80.
- **`charts/manifest` refuses every rule group's `name`** (ADR-041), once
  every application deploys with 2.3.0: 2.3.0 names a group by its file and
  still accepts `name: <the file's name>`, which 2.2.0 requires (`hazard:
  temporary`, templates/telemetry.yaml); the next version drops that clause.
- **The frozen `app` chart**: no application deploys through it since
  spwn-web's manifest; once spwn-web's first Deploy on `charts/manifest` is
  green, delete `charts/app` from the registry and studio-actions' branch
  `legacy/spwn-web`.
- **The founder's configuration**: one registry push account and one Infisical identity per repository; the
  Tailscale ACL and GitHub environment rules the security audit listed.
- **Checks that wait on code elsewhere**, not written as checks until then:
  signews-web and jterrazz-web `alive: /healthz` (a route in each app);
  signews-api's last pipeline run (a gauge
  `signews_pipeline_last_success_timestamp_seconds`); studio-alerts'
  deliveries (a counter `studio_alerts_deliveries_total{result}`);
  cloudflared, external-dns, Infisical and agentgateway (their `/metrics`
  scraped); OpenPanel's queue depth (openpanel-worker's metrics); an InfisicalSecret
  that stopped syncing (a kube-state-metrics `customResourceState` entry);
  disk used per hostPath volume (nothing offers it).
- **Each machine carries its role's name.** The founder deferred the rename
  until further notice. The cluster Mac `jterrazz-mac-mini` (100.122.88.89)
  becomes `studio-nucleus`. The agents Mac `jterrazz-mac-mini-new`
  (100.101.233.46) becomes `studio-vm-linux`, a role a VM will take over.
  Infrastructure uses the same IPs throughout. Leave `jterrazz-relay` alone.
  In the Tailscale admin console, uncheck the auto-generated name and rename
  each Mac. On each Mac, use `scutil --set` for `ComputerName`, `LocalHostName`
  and `HostName`. Replace `agent-mac` with `studio-vm-linux` in the tailnet
  policy (four uses, three in tests), then rename the Paperclip environment
  from `agent-mac` to `studio-vm-linux`. Merge [#66](https://github.com/jterrazz/studio-infrastructure/pull/66)
  to update every mention in this repository, then update the agent memory files.
- **Paperclip's agents get their own macOS account** (security S1, deferred by
  the owner on 2026-12-15 until the Mac or the VM changes). They run as
  `jterrazz.ops` (key `paperclip-environment` in `authorized_keys`, with no
  `from=` or `command=`), which can read `~/.config/studio-mcp/keys.env` (the
  founder's MCP token) and holds the ssh key of the cluster's Mac, so
  cluster-admin, every Secret and Infisical's credential. The fix is a
  separate user that sees `agents.mcp.json` and `MCP_TOKEN_AGENTS` alone,
  `from=` on the key, and no `source` of `keys.env` in `.zprofile`; set up
  with the new machine rather than retrofitted.
- **Rulesets on the public repositories' `main`** (security audit F6, deferred
  by the owner on 2026-12-15): studio-infrastructure and studio-actions have
  none, so `main` takes a force push or a deletion. A ruleset forbidding both,
  and requiring the `Check` status, keeps the owner's direct merges.
- **The Record CRD outlives its release.** It is a template of `cluster`, so
  an uninstall of that release deletes every Record; moving it to its own
  release or a `crds/` file is a chart change.
- **`render-diff` compares `matchExpressions`**, and pairs a renamed object
  with its old name (today a rename reads as one removed, one added).

## Standing work

- **Offsite backup** (deferred by the owner, 2026-12-15). The exports and the
  snapshots sit on the Mac, beside the data: a lost disk loses both. Backblaze
  B2 is the pick (10 GB free, then $6/TB/month; a provider other than
  Cloudflare, so losing that account loses no backup). The owner creates a
  private bucket (30-day lifecycle, Object Lock if offered), a key scoped to it
  with `writeFiles` and `listFiles` alone (a compromised node can neither read
  nor erase the history), and `B2_KEY_ID`, `B2_APPLICATION_KEY`, `B2_BUCKET`
  under `/host`. Then `rclone copy` of each night's `exports/<stamp>/` after a
  good export (ADR-031, already age-encrypted, not the snapshots) and a metric
  `studio_export_offsite_last_success_timestamp_seconds` with its rule.
- **The secrets leave Infisical with the offsite step.** Each night, a read-only
  identity exports every folder (prod, staging and the `studio-ci` project),
  age-encrypted like the data exports, and the copy goes offsite with them.
  Today Infisical is the only copy of every secret, `BACKUP_AGE_IDENTITY`
  included: losing the account loses the key to every backup. The recovery
  key is then kept by the owner outside any service it protects (password
  manager), the one secret that cannot be regenerated.
- **The restore drill runs by hand.** `make export-drill` needs
  `BACKUP_AGE_IDENTITY`, so nothing alerts when nobody ran it. Unblocked by a
  place that may hold the private key and run docker: the station server, or
  a second key the exports are also encrypted to, kept for the drill alone.
- **signews-api's volume carries 2.6 GB of `main.sqlite.bak-*`** (2026-12-14),
  which every nightly export archives again. The owner deletes them once a
  night's export has passed the drill.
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
    a new host spec beside `specs/specs/host/sshd/` reading it and the
    node.
  - I1, the roles cut: `site.yml` loses `resolved` and `tailscale` (keeping
    `tailscale/tasks/facts.yml` where k3s, cluster and cloudflare read it),
    `base` shrinks to the CI's apt list plus nftables and the data link with
    a `mountpoint -q` check, `security` to the guard, and the site-scoped
    OAuth pair leaves `group_vars/all/secrets.yml`. Proof: `make check`, the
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
    `make deploy`, `src/scripts/deploy.sh` and `inventories/orbstack.yml`.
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
    - rollback: stop the server, `orbctl start`. The OrbStack VM is
      deleted after a week of green Watch;
    - the old Mac mini is a test bench until then, its test server under
      its own name, never on 80, 443 or 6443.
  - HYPOTHESIS (2026-11-20): every app release is rebuilt by re-running its
    repository's deploy; settled by that inventory before the window. Open:
    the plan restored by mounting the same data folder; with a data disk,
    how today's data reaches it is not decided.
  - Starts with I0 once station's S1, S2 and S6 have landed; I1 to I7
    follow, then the cutover with all lots merged.
