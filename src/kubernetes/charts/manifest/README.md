# The manifest chart

This Helm chart turns one `manifest.yaml` into everything a unit needs in the
cluster: its workloads, volumes, secrets, routes, network rules, checks and
dashboards. Every unit of the estate goes through it, which is why they all
behave the same way.

This page says what the chart **renders**, and why. Three neighbours say the rest:

- [Units](../../../../docs/concepts/units.md): what a unit and a manifest are.
- [The manifest reference](../../../../docs/reference/manifest.md): what each key
  means. It is generated from `values.schema.json`, which refuses an unknown key.
- `values.yaml` holds every default, and `tests/` pins each behaviour.

## Who runs it

The helmfile of this repository deploys the Host and the Services. An
application's own CI deploys its `.infrastructure/manifest.yaml`, with the
version of the chart it pins.

| Kind | Namespace | Release | Secrets folder |
| --- | --- | --- | --- |
| Host | `host` | `host` | `/host` |
| Service | `<capability>-<service>` | `<service>` | `/services/<capability>/<service>` |
| Application | `<app>-<environment>` | the namespace's name | `/applications/<app>` |

**Environments.** Each `environments.<name>` of an Application is one release. Its
block is merged over the base: maps merge key by key, a list replaces. An
undeclared environment fails the render. A misspelt workload name does not: it
adds a second workload, so compare the rendered names.

**The context.** The deployer passes what a manifest cannot know, under `context`:
the environment and the image digest for an Application, the capability and the
node for a Service, and the content of every file the manifest names. A manifest
never writes `context`.

## Runtime

A unit runs one of three things:

- **Workloads** (`runtime.<workload>`). Each is a Deployment, or a CronJob if it
  has a `schedule`; all are in one release. In an Application, a workload without
  an `image` runs the one its CI just built. Pin an image only for another
  program, such as a database.
- **An upstream chart** (`runtime.chart`). The helmfile installs it as release
  `<service>`. This chart is installed beside it as `<service>-manifest` and adds
  what the vendor does not know: volumes, Secret, routes, network rules, Record.
  Set `selector` if the vendor's pods lack `app.kubernetes.io/instance`.
- **Something k3s already runs** (`runtime.bundled`), which is Traefik. Nothing is
  installed. The unit declares its connections and the `config` file that Ansible
  applies.

### What a workload gets without asking

| Behaviour | Rule |
| --- | --- |
| Memory limit | twice the request, unless `resources.memoryLimit` is set. No CPU limit |
| `NODE_OPTIONS` | `--max-old-space-size` at 75% of the request, from 512Mi up, unless the environment sets it |
| `PORT` | the workload's `port` |
| Telemetry names | `OTEL_SERVICE_NAME` and the environment attribute, for an Application |
| Rollout | `Recreate` if it mounts a volume, so that one writer runs at a time; `RollingUpdate` otherwise |
| Pull secret | `registry-credentials`, only for an image of the studio's registry |
| Ports | only the declared ones are exposed |

### What a workload may not do

Each container runs as user and group 1000, never as root, with no privilege
escalation, no Linux capability and the runtime's seccomp profile. `runAsRoot`
and `securityContext` declare the exceptions. Two limits hold whatever they say:

- The render refuses `privileged`, `allowPrivilegeEscalation` and any added
  capability but `NET_BIND_SERVICE`.
- An Application's root filesystem is read-only, and it cannot opt out. A
  Service's is writable unless its `securityContext` says otherwise.

### What a workload can ask for

- `migrate`: a command run once before the workload starts, in the same image.
- `files`: `<path in the pod>: <file in the unit's folder>`, mounted one by one
  from a ConfigMap.
- `hostAliases`: `<address>: [names]`, written to the pod's `/etc/hosts`. It
  serves a server that answers only to a name it resolves itself. It is never a
  way to reach another unit.

## Storage

A volume is a directory of the node, mounted through a PersistentVolume that is
kept when the release is deleted (`Retain`). A workload mounts it with
`mounts: { <volume>: <path> }`.

```yaml
storage:
  postgres:
    size: 10Gi
    path: /srv/studio/volumes/services/workspace/kaneo/postgres # a Service: absolute, always written
```

**Compare every path with the data on disk before a deploy.** A wrong one would
start a database empty, beside its data. Several rules guard against that:

- **`path` is required**, and never derived.
  - A Service writes the absolute directory,
    `/srv/studio/volumes/services/<capability>/<service>/<volume>`. `make check`
    compares it with the grammar of `files/names.yaml`.
  - An Application writes a path relative to its own root,
    `/srv/studio/volumes/applications/<app>/<environment>`; `.` means
    `<root>/<volume>`. It cannot leave that root: admission refuses it too.
- **No two volumes share or nest a directory**, in one unit or across units. The
  render fails.
- **The directory must already exist** (`hostPath.type: Directory`). On a node
  that holds data, a missing directory means a wrong path, not a new volume.
- **A claim is reserved** on the PersistentVolume (`claimRef`), so no other claim
  can take it.
- **`tests/storage_test.yaml` lists every Service's directory by hand.** A new
  volume adds a line. An existing line changes only with a migration of its data.

**To create the directories on a new node**, run the platform playbook with
`-e platform_create_volumes=true`: it creates the Services' from the catalog. An
Application's is created before its first deploy
([Add an application](../../../../docs/guides/add-an-application.md)).

**To change `hostPath.type`** on a volume that exists, delete the
PersistentVolume object and create it again. The API server refuses to edit it.
The directory and its content are not touched. Never move the object to another
release by editing its annotations.

**To leave a volume out of the nightly export**, write `backup: none`: a cache, a
queue, or data its owner already exports. The chart copies it to the
PersistentVolume, where the export reads it. A volume that says nothing is
exported.

The helmfile also passes `context.nodeName`, which ties the volume to its node. An
application's CI omits it.

## Secrets

A manifest names keys, never values and never a folder: the folder derives from
the unit's identity, as in the table above.

- `secrets: [KEY]` gives the key as an environment variable.
- `secretFiles: { <path>: KEY }` gives it as a file.
- `secretFiles: { <path>: <secret>/<key> }` mounts a Secret that the deploy itself
  writes.

A Service copies only the keys it names into `<unit>-secrets`. An Application
copies its whole folder by default.

## Connections

[Connections](../../../../docs/concepts/connections.md) explains why a flow needs
both sides. From them the chart renders:

- **Network rules.** Each `to` of an `exposes` entry opens the provider's side;
  each `consumes` opens the consumer's. If the provider does not admit the
  consumer, the render fails, instead of a call that times out later. An
  Application's namespace also gets `default-deny` and `allow-dns`; the `cluster`
  chart gives a Service's namespace its own baseline.
- **Routes.** An entry with a `host` becomes an IngressRoute, on the `tunnel`
  entrypoint for `to: [internet]` or `websecure` for `to: [tailnet]`, with its
  Middlewares and its smoke test (`studio.jterrazz.com/smoke-*`). `except` leaves
  a path out. A `*.zone` host renders the zone's wildcard certificate instead.
- **Environment.** A consumed capability adds its `capability.env` to the
  consumer's workloads. A value the workload sets itself wins.
- **Scraping.** `scrape: /path`, on an entry whose `to` names `victoria-metrics`,
  annotates the pods, for one entry per workload. The pods of an upstream chart
  are annotated in that chart's values.
- **Clients.** `clients`, for a Service only, creates one ServiceAccount per name,
  with no pod and no rights. It is the identity of a caller outside the cluster,
  which the unit judges itself. The MCP gateway uses it
  ([ADR-038](../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

### Grants

A few Applications need a right that no manifest can give itself. It is written in
`src/kubernetes/policy/applications.yaml`, and `make generate` copies it to
`files/generated/grants.yaml`, which both charts read.

| Grant | Gives |
| --- | --- |
| `records` | a ServiceAccount that may list the Records, and port 6443 to call the API server |
| `checked-units` | the network path to every port that a declared check names, and nothing else |
| `gateway-mcp` | a one-hour token for the MCP gateway, mounted by the `cluster` chart's admission policy `mcp-reader`, in production only |

An Application whose manifest uses `records` or `checked-units` without the grant
fails its render. Port 6443 is open to any address, because the network policy is
applied after the API server's address has been translated to the node's.

### The catalog

To render a `consumes`, the chart must know the other unit. It reads
`files/generated/catalog.yaml`, which lists each Service's namespace, pod labels,
ports, consumers, capabilities and volume directories. `make generate` writes it
from the folders, and `make check` refuses a stale copy.

It is a file, not a question to the live cluster (`lookup`), so tests and an
application's CI see what a deploy sees. The price is a delay: an Application sees
a change to a Service when it pins a chart version that contains it.

## Health

[Health](../../../../docs/concepts/health.md) explains why probes and checks are
different things. The chart does four things with them:

- **It renders `health.probes`** for the kubelet. `ready` decides readiness;
  `alive` decides startup and restarts. Without `alive`, `ready` does all three.
  `exec` runs a command instead.
- **It resolves each check's address** into the Record: the Service of the
  connection or workload it names. A check never crosses Traefik, so an ingress
  outage turns Traefik red and not every unit behind it.
- **It adds the checks nobody wrote.** A route without an `http` check gets one
  from its smoke test, unless that test is a `POST`, since a check only reads. An
  MCP entry without a check gets one, unless it says `smoke: false`: that server
  answers nobody without a credential, and the prober holds none.
- **It admits the prober** on each checked port.

A fact is a check or an alert rule, never both. If a rule already names its
culprit (a certificate, a scrape target, a crash loop), it stays a rule. The
prober that runs the checks is another unit. Before writing a check, make sure its
source has [the signal it needs](../../../../docs/concepts/health.md#what-a-check-can-prove).

## Records

Each release writes one `Record`, named after the unit, in its namespace
(`templates/records.yaml`). It says what the unit is, exposes, consumes and
checks, with every address resolved. The prober and Studio OS read it
([Records](../../../../docs/reference/records.md)).

## Telemetry

A unit ships Grafana's own files: `telemetry/dashboards/<kind>.json` and
`telemetry/alerts/<name>.yaml`. The chart derives their identity and refuses a
file that writes its own
([ADR-041](../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)):

- **Folder**: `Services/<capability>/<service>`, `Applications/<app>` or `Host`.
- **Dashboard**: its uid, title and tags come from the unit and the file name.
- **Rule group**: one per file, named after it. `runtime.yaml` is `runtime`.
- **No repetition**: a rule whose title repeats the unit's name fails the render.
- **No templates**: a dashboard is a full Grafana document, and only for questions
  specific to the unit. Studio OS already links each host to the Ingress dashboard.

Every environment renders these files, so a bad one fails in staging. Only the
main release (`prod` for an Application) installs them, so an alert never exists
twice.

## Versions

The chart is published as `oci://registry.internal.jterrazz.com/charts/manifest`
by the Publish job of the main pipeline. **A published version never changes.**

**If you change a packaged file**, raise `version:` in `Chart.yaml` and add a line
to `../manifest.digests`, with the output of `make chart-digest`. This README,
`tests/`, `ci/` and the changelog are not packaged, so they need neither.

Three guards hold that rule:

- `make check` fails if the packaged chart does not match its version's line.
- The publisher refuses a version without a recorded digest, or one that the
  registry already holds with other content.
- An application pins the version and the digest in its `chart.lock`, and its CI
  refuses any difference. It gets a change by moving that pin.

The digest covers the content of the packaged files, not the archive: the sha256
of each file, sorted by path, then the sha256 of that list
(`tools/deliver/chart.sh digest`).

## Fixtures and tests

`helm unittest --strict .` runs ten suites, one per promise. The example manifests
under `ci/` feed the renders. [Test](../../../../docs/guides/test.md#1-run-the-tree-side-checks)
says what each proves. To see what a change does to the rendered releases, run
`make diff`.
