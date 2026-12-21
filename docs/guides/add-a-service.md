# Adding a service

How to bring a third-party tool onto the cluster: one folder with one manifest,
deployed when the pull request merges. The founder's own code follows
[another guide](add-an-application.md).

> Before: [Units](../concepts/units.md). Next: [Add a check](add-a-check.md),
> [Add an alert](add-an-alert.md).

Copy an existing neighbour rather than starting from nothing. Every key is in
[the manifest reference](../reference/manifest.md).

```mermaid
flowchart LR
  F["services/&lt;capability&gt;/&lt;service&gt;/<br/>manifest.yaml"] --> C["The manifest chart"]
  C --> W["Workloads, volumes, Secret"]
  C --> N["Routes, network policies"]
  C --> R["Record: identity, flows, checks"]
```

No list of services exists. The folder alone gives the release, the namespace,
the secrets path and the Grafana folder. Only two facts are written elsewhere,
because the platform decides them: a budget or privilege beyond the default
(step 1), and what a private route answers to a stranger (step 5).

## 1. Choose its place

Create `src/kubernetes/services/<capability>/<service>/`.

- **The capability** is what the tool brings. Prefer
  [an existing one](../concepts/architecture.md#what-runs).
- **The service** takes the software's name, never its role: `grafana`, not
  `dashboards`.

The namespace becomes `<capability>-<service>`. Add a line to
`src/kubernetes/policy/cluster.yaml` only if the tool:

- needs more than the default budget: 10 pods, 512Mi of memory requested, 1Gi as
  a limit (`quota.overrides`);
- cannot run under the `restricted` security level (`podSecurity.exceptions`).

Justify that line in the pull request. It is a grant.

## 2. Fill the folder

```text
<service>/
  manifest.yaml       kind: Service, identity.name: <service>
  README.md           why it is here, its limits, its alerts
  upstream/           what the tool reads in its own format
  telemetry/          its dashboards and alert rules, if any
  tests/              proofs of its config, if any
```

The README is required. Its `## Alerts` section is the runbook, and
`make check` fails without it.

## 3. Say how it runs

| The tool ships | Write | Example |
| --- | --- | --- |
| an image | one `runtime.<workload>` per process | `zot`, or `kaneo` for several |
| a Helm chart | `runtime.chart`, its values in `upstream/values.yaml` | `victoria-metrics` |
| neither | `image/Dockerfile`, and the tag it publishes | `openknowledge` |

- **Pin an image by tag and digest**: `name:tag@sha256:...`, the digest of the
  multi-architecture index.
- **Write only what differs from the upstream default**
  ([Develop](develop.md#editing-config)).
- **A workload runs as uid 1000 with no privilege.** If the image cannot, add a
  `securityContext` with a comment that says why.
- **A chart that defines resource types other units use** needs `crds: true`. It
  is then installed first.

## 4. Declare its data

```yaml
storage:
  data:
    size: 2Gi
    path: /srv/studio/volumes/services/<capability>/<service>/data
```

1. **Write the path in full**, and add it to
   `src/kubernetes/charts/manifest/tests/storage_test.yaml`. It is never derived:
   a wrong path would start a database empty.
2. **Create the directory before the first deploy.** No deploy creates one on a
   machine that holds data. Check first that the Mac's share is mounted and the
   path unused.

   ```bash
   manifest=src/kubernetes/services/<capability>/<service>/manifest.yaml
   directory=$(yq -er '.storage.data.path' "$manifest")
   orb -m studio-infrastructure -u root mkdir -p "$directory"
   ```

3. **Decide its backup.** A path under `/srv/studio/volumes` is on the Mac and survives a
   rebuild of the machine. One under `/var/lib/studio` is lost with it. Every volume is
   exported each night. Write
   `backup: none` only for what can be rebuilt, such as a cache.

## 5. Declare its secrets, flows and health

- **Secrets**: list the keys each workload reads. The founder creates them in
  Infisical, under `/services/<capability>/<service>`.
- **Flows**: `exposes` says who may reach it, `consumes` what it uses. Both ends
  must agree ([Connections](../concepts/connections.md)).
- **A private host**: `host: <service>.internal.jterrazz.com`, `to: [tailnet]`.
  Then add its line to `src/kubernetes/policy/private-routes.yaml`: what it
  answers to someone without access. The live tests fail while the file and the
  routes differ, so update it as well when a route is renamed or removed.
- **A public host in a new zone** needs [two more steps](develop.md#network).
- **Health**: `probes` for Kubernetes, `checks` for the prober. An internal tool's
  check is a `warning` ([Add a check](add-a-check.md)).

## 6. Raise the chart's version

The chart carries the catalog of services, so a new service is a new chart
version. Raise it as described in [Develop](develop.md#before-you-commit), then:

```bash
make generate    # refresh the catalog
make check       # render, test, compare the snapshots
make diff        # must show this service, and nothing else
```

Read a snapshot's difference before you accept it with `helm unittest -u`.

## Prove it

Merge, follow the deploy ([Release](release.md)), then check that:

- `kubectl get records -n <capability>-<service>` shows its Record;
- `kubectl get infisicalsecret -n <capability>-<service>` is `Ready`;
- Studio OS shows the unit with its checks green;
- `make test VANTAGE=auto` passes, its routes included.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The helmfile fails on `identity.name` | the name differs from the folder | make them equal |
| The pod stays `ContainerCreating`, with a hostPath error | the directory does not exist | step 4, for a new service only. Otherwise data is missing: stop |
| The pod restarts on a permission error | the image cannot run as uid 1000, or does not own its directory | a `securityContext` with its reason, or `chown` the directory |
| `InfisicalSecret` is not `Ready` | the folder or a key is missing | the founder creates it |
| A consumer's render fails | this service does not name it in `to` | add it, then step 6 |
| The render refuses a shared directory | two volumes overlap | choose a path under the unit's own root |
