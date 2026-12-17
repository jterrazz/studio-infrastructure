# Adding a service

How a third-party tool joins the platform: one folder, one manifest, and
nothing else to register. A tool is a Service when someone else wrote its
code; the founder's own code is an Application, in its own repository
([ADR-037](../decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

> **For:** whoever brings a new tool onto the cluster.
> **Before:** [Units](../concepts/units.md), [Names](../concepts/names.md), [Develop](develop.md).
> **Next:** [Add a check](add-a-check.md), [Add an alert](add-an-alert.md), [Release](release.md).

## When to use this

A tool the founder did not write must run on the cluster. Every key below is
in [the manifest reference](../reference/manifest.md); an existing sibling
is always the best template.

## What you will not do

The design removes most registration steps, and looking for them wastes
time. The helmfile derives the release from the folder, the namespace
`services-<capability>` from the capability's folder, the secrets path, the
Grafana folder and the Record from the unit's identity
([ADR-032](../decisions/032-a-capability-is-the-one-name-of-a-platform-service.md)).
No list of services exists anywhere to add a line to.

```mermaid
flowchart LR
  F["services/&lt;capability&gt;/&lt;service&gt;/<br/>manifest.yaml"] --> H["helmfile<br/>derives the release"]
  H --> C["charts/manifest"]
  C --> W["Workloads, volumes, Secret"]
  C --> N["Routes, NetworkPolicies"]
  C --> R["Record: identity, flows, checks"]
  R --> P["prober, os"]
```

## 1. Pick its capability

The capability is what the tool brings, and its folder under
`src/kubernetes/services/`: `networking`, `secrets`, `registry`,
`telemetry`, `analytics`, `workspace`, `ai`. Prefer an existing one: a
capability is a namespace, so it is also a security boundary.

A new capability is a new folder, and its namespace follows. Only if its
pods need more than the `baseline` Pod Security level does it need a line,
in `src/kubernetes/policy/cluster.yaml` (`podSecurity.exceptions`), a grant
to justify in the pull request.

## 2. Write its folder

```text
src/kubernetes/services/<capability>/<service>/
  manifest.yaml       kind: Service, identity.name: <service>
  upstream/           what the tool reads in its own format
  telemetry/          its dashboards and alert rules, if it has its own
  tests/              proofs of its own config, if any
  README.md           what it is, why it is here, its boundaries, what is not in code, its alerts
```

Name the unit after the software, not its role: the capability already says
the role, and a change of vendor is a new unit with new data, so the name
never lies. `identity.name` is the folder's name, or the helmfile fails.
The README is owed, with an `## Alerts` section: the alert catalogue is
generated from it and fails without one.

## 3. Say how it runs

- **It ships an image**: one `runtime.<workload>` per process, the image
  pinned by tag and digest (`name:tag@sha256:...`, the multi-arch index
  digest, updated with the tag in one pull request), its config files mounted
  with `files:` from `upstream/`. `plan` is the multi-workload example,
  `zot` the single one.
- **It ships a Helm chart**: `runtime.chart` (`repository`, `name`,
  `version`, `values: upstream/values.yaml`). The helmfile installs it as
  `<service>` and this chart as `<service>-manifest` beside it, for what the
  upstream chart does not know (volumes, Secret, routes, policy, Record).
  Add `crds: true` when other units use its CRDs. `victoria-metrics` is the
  example.
- **It ships neither**: `image/Dockerfile`, and an image named
  `registry.internal.jterrazz.com/<service>:<version>-<revision>`
  ([Release](release.md#4-ship-an-image-built-here)). `openknowledge` is the
  example.

Check every value against the upstream default and write only what differs
([Develop](develop.md#editing-config)). A workload runs as uid 1000 with
every capability dropped; an image that cannot is a `securityContext` with a
comment that says why.

## 4. Its data, if any

```yaml
storage:
  data:
    size: 2Gi
    path: /srv/studio/volumes/services/<capability>/<service>/data
```

- **`path` is absolute and always written**, under the root the names
  grammar gives the unit. It is the one fact never derived: a derived path
  that differed from where the data is would start a datastore empty. Add
  the line to `charts/manifest/tests/storage_paths_test.yaml`.
- **Create the directory before the first deploy.** A volume is
  `hostPath.type: Directory` and refuses a directory that does not exist,
  and no deploy creates one on a node that holds data. For a new Service
  only, substitute the reviewed manifest and volume key. Verify the Mac
  share is mounted and the path unused before creating it.

  ```bash
  manifest=src/kubernetes/services/analytics/example/manifest.yaml
  directory=$(yq -er '.storage.data.path' "$manifest")
  orb -m studio-infrastructure -u root mkdir -p "$directory"
  ```

- **Decide its backup.** Every volume is exported nightly unless it says
  `backup: none`, a decision for what is rebuilt: a cache, a queue, a
  registry, telemetry ([Back up and restore](back-up-and-restore.md)).
- **State that survives a repave only if it should.** A path under
  `/srv/studio/volumes` is on the Mac and survives; one under
  `/var/lib/studio` is in the VM and is lost with it (Grafana's choice).

## 5. Its secrets, flows and health

- **Secrets**: list the keys each workload reads (`secrets: [KEY]`). They
  come from Infisical `/services/<capability>/<service>`, a folder the
  founder creates; nobody else sees a value
  ([Secrets](../concepts/secrets.md)).
- **Flows**: `connections.exposes` with `to:` for who may reach it,
  `consumes` for what it reaches. A flow exists only when both sides
  declare it ([Connections](../concepts/connections.md)).
- **A host**: a private route is `host: <name>.internal.jterrazz.com`,
  `to: [tailnet]`. Name the host after the product a person opens
  (`grafana`, `plan`) or the contract a client configures (`registry`,
  `gateway-ai`), never after the software behind a contract
  ([Names](../concepts/names.md)). A new public zone is
  [two steps](develop.md#dns-has-exactly-three-owners).
- **Health**: `probes` for the kubelet, `checks` for the prober
  ([Add a check](add-a-check.md)). An internal tool's service check is
  `warning`: `critical` is for public harm or imminent irreversible loss.

## 6. Regenerate and prove

```bash
make generate      # the catalog lists every Service: regenerate it
# invariant: bump the manifest chart and append its digest here (Develop).
make reference     # the generated reference pages
make alerts-reference  # include the new checks and rules
make check         # renders it, judges it, runs the snapshots
make render-diff   # what it adds to the cluster, and nothing else
```

The catalog is packaged in the chart. Before `make reference`, record the
new version and digest ([Develop](develop.md#before-you-commit)). Read the
snapshot diff before `helm unittest -u` accepts it.

## Prove it

A merge deploys it ([Release](release.md)). Then:

- `kubectl get records -n services-<capability>` shows its Record;
- os shows the unit with its checks green;
- `make smoke` probes its routes;
- `kubectl get infisicalsecret -n services-<capability>` is `Ready`.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The helmfile fails on `identity.name` | the name differs from the folder | rename one |
| The pod stays `ContainerCreating` with a hostPath error | the volume's directory does not exist | verify the share first. Create only for a new install (step 4) |
| The pod crash-loops on permissions | the image cannot run as uid 1000, or the directory's owner is wrong | a commented `securityContext`, or `chown` the directory |
| `InfisicalSecret` is not `Ready` | the folder or a key is missing | the founder creates it in Infisical |
| A consumer's render fails | this Service's `to` does not name it | add it, `make generate`, bump the chart |
| The render fails on a shared directory | two units' volumes nest | pick a path under the unit's own root |
