# The tools

Other people's software, chosen because one person can run it. Each tool has one folder. Its README says why it
is here, what it cannot do, and what to do when it alerts.

## What each brings

The folders are grouped by what they bring, called a **capability**.

| Capability | Brings | Tools |
| --- | --- | --- |
| [`networking`](networking/README.md) | the two ways in, DNS, certificates | [traefik](networking/traefik/README.md), [cloudflared](networking/cloudflared/README.md), [external-dns](networking/external-dns/README.md), [cert-manager](networking/cert-manager/README.md) |
| [`telemetry`](telemetry/README.md) | metrics, logs, traces, health, alerts | [grafana](telemetry/grafana/README.md), [victoria-metrics](telemetry/victoria-metrics/README.md), [victoria-logs](telemetry/victoria-logs/README.md), [victoria-traces](telemetry/victoria-traces/README.md), [otel-collector](telemetry/otel-collector/README.md), [kube-state-metrics](telemetry/kube-state-metrics/README.md), [health](telemetry/health/README.md) |
| [`ai`](ai/README.md) | models, tools for agents, and the place that directs the agents | [cli-proxy-api](ai/cli-proxy-api/README.md), [agentgateway](ai/agentgateway/README.md), [paperclip](ai/paperclip/README.md) |
| `workspace` | the shared knowledge base, and an archive of boards | [openknowledge](workspace/openknowledge/README.md), [kaneo](workspace/kaneo/README.md) |
| `analytics` | what visitors read on the public sites | [openpanel](analytics/openpanel/README.md) |
| `secrets` | each unit's secrets, from Infisical | [infisical](secrets/infisical/README.md) |
| `registry` | container images, and the published chart | [zot](registry/zot/README.md) |
| `agents` | two readers of the machine itself. Not AI agents | [node-exporter](agents/node-exporter/README.md), [node-logs](agents/node-logs/README.md) |

`make -s generate VIEW=services` lists every tool with its workloads, volumes and hosts.
The inventory reads the manifests together. Keep one YAML document per file and define each
anchor in the file that uses it. If the batch fails, the reader checks the files in order so
you see the first error.

## Add a service

You write one folder. The platform gives it a release, a namespace, a place for its secrets and a Grafana folder.

This is for someone else's software. The studio's own code follows
[another guide](../../../docs/guides/add-an-application.md). Copy a neighbour rather than starting from nothing.

**Four things live outside the folder:** a larger budget (step 1), the volume's directory (step 4), what a private
address answers to a stranger (step 5) and the chart's version (step 6).

### 1. Choose its place

Create `src/kubernetes/services/<capability>/<service>/`.

- **The capability** is what the tool brings. Prefer [an existing one](#what-each-brings).
- **The service** takes the software's name, never its role: `grafana`, not `dashboards`.

The namespace becomes `<capability>-<service>`. It starts with 10 pods and this budget:

| Resource | Requested | Limit |
| --- | --- | --- |
| Memory | 512Mi | 1Gi |
| CPU | 500m | none |

If the tool needs more, or cannot run under the `restricted` security level, add a line to
`src/kubernetes/policy/cluster.yaml` (`quota.overrides` or `podSecurity.exceptions`). It grants a right, so justify
it in the pull request.

### 2. Fill the folder

```text
<service>/
  manifest.yaml   what it is
  README.md       why, limits, alerts
  upstream/       the tool's own files
  telemetry/      dashboards and rules
  tests/          proofs of its config
```

Only the first two are required. In `manifest.yaml`, `kind` is `Service` and `identity.name` is the folder's name.
The README needs an `## Alerts` section: it is the runbook, and `make check` fails without it.

### 3. Say how it runs

| The tool ships | Write | Example |
| --- | --- | --- |
| an image | one `runtime.<workload>` per process | `zot`, or `kaneo` for several |
| a Helm chart | `runtime.chart`, its values in `upstream/values.yaml` | `victoria-metrics` |
| neither | `image/Dockerfile`, and the tag it publishes | `openknowledge` |

- **Pin an image by tag and digest**, `name:tag@sha256:...`, because a tag can be published again. Take the digest
  of the multi-architecture index.
- **Write only what differs from the tool's default.**
- **It runs as user 1000, with no privilege.** If the image cannot, add a `securityContext` and a comment that says
  why.
- **A chart that defines resource types other units use** needs `crds: true`, so that it is installed first.

### 4. Declare its data

```yaml
storage:
  data:
    size: 2Gi
    path: /srv/studio/volumes/services/<capability>/<service>/data
```

1. **Write the path in full**, and add it to `src/kubernetes/charts/manifest/tests/storage_test.yaml`. Nothing
   derives it, because a wrong path would start a database empty.
2. **Create the directory before the first deploy.** No deploy creates one on a machine that holds data. First check
   that the Mac's share is mounted and that the path is unused.

   ```bash
   manifest=src/kubernetes/services/<capability>/<service>/manifest.yaml
   directory=$(yq -er '.storage.data.path' "$manifest")
   orb -m studio-infrastructure -u root mkdir -p "$directory"
   ```

3. **Decide its backup.** It is exported each night. Write `backup: none` only for what can be rebuilt,
   such as a cache. A path under `/srv/studio/volumes` survives a rebuild of the machine. One under
   `/var/lib/studio` does not.

### 5. Declare its secrets, connections and health

| Subject | Write |
| --- | --- |
| Secrets | the names each workload reads. The maintainer creates them in Infisical, under `/services/<capability>/<service>` |
| Connections | `exposes` for who may reach it, `consumes` for what it uses. [Both sides name each other](../charts/manifest/README.md#connections) |
| A private address | `host: <service>.internal.jterrazz.com`, `to: [tailnet]`, and a line in `src/kubernetes/policy/private-routes.yaml` |
| A public address in a new zone | [a few more steps](../../../docs/guides/develop.md) |
| Health | `probes` for Kubernetes, `checks` for the prober. An internal tool's check is a `warning` ([Add an alert](../../../docs/guides/add-an-alert.md)) |

- **The line in `private-routes.yaml`** says what the address answers to someone without access, such as
  `workspace-kaneo/kaneo-web: [GET, /api/workspace, 401]`. The live tests fail while it is missing, so change it too
  when a route is renamed or removed.
- **A route and an MCP endpoint each get a check for free.** It needs its entry under `## Alerts` like any other. The
  name is the connection's, with `-mcp` added for an MCP endpoint.

### 6. Raise the chart's version

The chart contains the list of services, so a new service is a new chart version. Raise it
([how](../charts/manifest/README.md#versions)), then:

```bash
make generate    # refresh the catalog
make check       # render, test, compare the snapshots
make diff        # must show this service, and nothing else
```

Read a snapshot's difference before you accept it with `helm unittest -u`.

### Prove it

Merge, follow [the deploy](../../../docs/guides/release.md), then check four things:

- `kubectl get records -n <capability>-<service>` shows its Record.
- `kubectl get infisicalsecret -n <capability>-<service>` says `Ready`.
- Studio OS shows the unit with its checks green.
- `make test VANTAGE=auto` passes.

### If it goes wrong

| Symptom | Cause | What to do |
| --- | --- | --- |
| The helmfile fails on `identity.name` | it differs from the folder | make them equal |
| The pod stays `ContainerCreating`, with a hostPath error | the directory does not exist | step 4, for a new service only. Otherwise data is missing: stop |
| The pod restarts on a permission error | the image cannot run as user 1000, or does not own its directory | a `securityContext` with its reason, or `chown` the directory |
| `InfisicalSecret` is not `Ready` | the folder or a key is missing | the maintainer creates it |
| A consumer's render fails | this service does not name it in `to` | add it, then step 6 |
| The render refuses a shared directory | two volumes overlap | choose a path under the unit's own root |
