# Adding a service

How a third-party tool joins the platform. A tool is a Service when someone
else wrote its code; the founder's own code is an application, in its own
repository ([Add an application](add-an-application.md),
[ADR-037](../decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).
Every key below is [the manifest reference](../reference/manifest.md).

## 1. Pick its capability

The capability is what the tool brings, and its folder under
`src/kubernetes/services/` ([ADR-032](../decisions/032-a-capability-is-the-one-name-of-a-platform-service.md)).
Prefer an existing one. A new capability is a new namespace: add
`services-<capability>` with its Pod Security level to
`src/kubernetes/charts/cluster/values.yaml` (a change to `charts/cluster`,
which deploys first).

## 2. Write its folder

```text
src/kubernetes/services/<capability>/<service>/
  manifest.yaml       kind: Service, identity.name: <service>
  upstream/           what the tool reads in its own format
  telemetry/          its dashboards and alert rules, if it has its own
  README.md           what, why here, its boundaries, what is not in code
```

`identity.name` is the folder's name, or the helmfile fails. The README is
owed: the template is any sibling's (four headings, each short).

## 3. Say how it runs

- **It ships an image**: one `runtime.<workload>` per process, the image
  pinned by tag and digest (`name:tag@sha256:…`, the multi-arch index digest;
  Renovate moves both in one PR), its config files mounted with `files:` from
  `upstream/`. `plan` is the multi-workload example, `zot`
  the single one.
- **It ships a Helm chart**: `runtime.chart` (`repository`, `name`, `version`,
  `values: upstream/values.yaml`). The helmfile installs it as `<service>` and
  this chart as `<service>-manifest` beside it, for what the upstream chart
  does not know (volumes, Secret, routes, policy, Record). `crds: true` when
  its CRDs are used by other units. `victoria-metrics` is the example.
- **It ships neither**: `upstream/Dockerfile`, and an image named
  `registry.internal.jterrazz.com/<service>:<version>-<revision>`
  ([Release](release.md#images-built-here)). `openknowledge` is the example.

Check every value against the upstream default and write only what differs
([Develop](develop.md#editing-config)). The workload runs as uid 1000 with
every capability dropped; an image that cannot is a `securityContext` with a
comment that says why.

## 4. Its data, if any

```yaml
storage:
  data: { size: 2Gi, path: /srv/studio/volumes/<service> }
```

`path` is absolute and always written. Add the line to
`charts/manifest/tests/storage_paths_test.yaml`. A Service's volume refuses a
directory that does not exist, and no deploy creates one on a node that holds
data, so create it on the node before the first deploy:
`orb -m studio-infrastructure -u root mkdir -p /srv/studio/volumes/<service>`.
Every volume is exported nightly unless it says `backup: none` (a cache, a
queue, what is rebuilt).

## 5. Its secrets, flows and health

- **Secrets**: list the keys each workload reads (`secrets: [KEY]`); they come
  from Infisical `/services/<capability>/<service>`, which the founder creates.
- **Flows**: `connections.exposes` with `to:` for who may reach it, `consumes`
  for what it reaches ([Connections](../concepts/connections.md)). A private
  route is `host: <name>.internal.jterrazz.com`, `to: [tailnet]`; a public
  zone is [two steps](develop.md#dns-has-exactly-three-owners).
- **Health**: `probes` for the kubelet, `checks` for the prober
  ([Add a check](add-a-check.md)).

## 6. Prove it, then merge

```bash
make generate       # every Service is in the catalog: regenerate it, then bump charts/manifest's version
make check         # renders it, judges it, runs the snapshots (helm unittest -u, then read the diff)
make render-diff   # what it adds to the cluster
```

A merge deploys it. `make smoke` afterwards probes its routes, and its Record
appears in `kubectl get records -A`.
