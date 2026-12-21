# Adding an application

How to put the founder's own code on the cluster. The application stays in its
own repository and deploys itself; this repository only grants it a place. For a
third-party tool, [add a service](add-a-service.md) instead.

> Before: [The boundary](../concepts/boundary.md). Next:
> [Add a check](add-a-check.md). Exact terms:
> [the deploy contract](../reference/deploy-contract.md).

```mermaid
sequenceDiagram
  participant P as This repository
  participant F as Founder
  participant A as Application repository
  participant K as Cluster

  A->>A: 1. writes its manifest
  P->>K: 2. grants its environments and hosts
  F->>F: 3. creates its secrets and GitHub environment
  P->>K: 4. creates its data directory, if it has one
  A->>K: 5. deploys, as its GitHub identity
```

## 1. In the application's repository

1. **Name the application after the repository**, `<brand>-<role>`:
   `signews-api`. The name becomes its image, namespace, volume and secrets
   folder.
2. **Build an image that only starts the application**
   ([Dockerfile](../reference/dockerfile.md)). A migration is declared in the
   manifest as `migrate`, not run by the image.
3. **Write `.infrastructure/manifest.yaml`:**

   ```yaml
   apiVersion: studio.jterrazz.com/v2
   kind: Application
   identity: { name: my-app, title: My app, description: Serves the public site. }
   runtime:
     my-app: { port: 3000, resources: { cpu: 50m, memory: 256Mi } }

   health:
     probes: { my-app: { ready: /health } }
   environments:
     prod:
       deploy: release
       connections:
         exposes: [{ name: web, kind: http, host: my-app.jterrazz.com, to: [internet] }]
   ```

   The workload has the application's name, so CI knows where to put the image it
   built. `deploy: push` ships on every push to `main`, `deploy: release` on a
   `v*` tag.
4. **Add a deploy workflow** that calls the shared one of
   [studio-actions](https://github.com/jterrazz/studio-actions), with
   `permissions: { contents: read, id-token: write }` and no secret.
5. **Write a README with an `## Alerts` section**: the runbook its checks link
   to. Dashboards and rules, if any, go in `.infrastructure/telemetry/`.

## 2. In this repository

Add one entry to `src/kubernetes/policy/applications.yaml`. Each line is a grant,
reviewed like a permission.

```yaml
applications:
  my-app:
    instances: {prod: release}
    routes:
      prod:
        tunnel: [my-app.jterrazz.com]
```

| Key | Grants |
| --- | --- |
| `instances` | a namespace per environment, and when each ships. It matches `deploy:` |
| `routes` | the hosts it may answer for: `tunnel` for the internet, `websecure` for the tailnet |
| `quota` | more memory or volumes than the default |
| `grants` | a special right: `records` lists every Record, `checked-units` reaches the units to check, `gateway-mcp` mounts a one-hour credential for the MCP gateway |
| `repository` | the repository that deploys it, only when the names differ |

Two cases need more:

- **A private host** also needs a line in
  `src/kubernetes/policy/private-routes.yaml`: what it answers to someone without
  access.
- **A service it calls** must name it in its own `to`. Contracts open to all
  applications, such as `telemetry`, already do. Otherwise add the name, publish a
  new chart version, then move the application's pin to it.

Merge and deploy this first. Never copy the application's manifest here.

## 3. For the founder

- **Infisical**: create `/applications/<app>` in `studio-infrastructure`, in each
  environment, with the keys the manifest lists.
- **GitHub**: create an environment that deploys only from `main` or a `v*` tag.
  Without that rule, any branch could join the private network.
- **Better Stack**: add a monitor if the application is public
  ([Connect alert monitors](connect-alert-monitors.md)).

## 4. Its data, if any

A deploy never creates a data directory. For a **new** environment, the operator
creates it once, from this repository on the cluster's Mac, while CI is idle:

```bash
make volumes APP=my-app ENVIRONMENT=prod \
  MANIFEST=../my-app/.infrastructure/manifest.yaml
```

Run it as the account that owns `~/.local/share/studio-infrastructure`. Use the manifest about to ship and the chart version studio-actions pins. Compare
the paths it prints with the ones you expect.

If the environment already exists, the command only verifies. **A missing
directory then means missing data**: stop, and look at the mount and the backups.
Never use this command to recover or to rename. A new volume in
an environment that already runs is a storage change to plan, not a case for this command.

A workload with a volume stops before its successor starts, so each deploy is a
few seconds of outage: 15 to 17 on `signews-api`.

## 5. Deploy

Ship it the way its manifest says: a push to `main`, or a `v*` tag. The pipeline
renders the manifest, builds the image, signs a
statement of its digest, then installs it.

## Prove it

- The Deploy run is green.
- `kubectl get records -n my-app-prod` shows its Record.
- Studio OS shows the unit with its checks green.
- `make test VANTAGE=auto` passes, its routes included.
- Its dashboards, if any, are in Grafana under `Applications/my-app`.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The pipeline refuses a host before building | the host is not granted on `main` here | step 2, then deploy the platform |
| Admission denies the deploy | the release holds something the manifest would not render | read the rule it names. Never widen the policy to pass |
| `consumes` fails to render | the service does not admit it, or the pinned chart is too old | add the consent, publish, move the pin |
| The pod waits for its volume | the directory does not exist | step 4 |
| `InfisicalSecret` is not `Ready` | the folder is missing in that environment | the founder creates it. Staging and prod are separate |
| CI cannot join the tailnet | the branch or tag is not admitted | deploy from `main` or a `v*` tag |
