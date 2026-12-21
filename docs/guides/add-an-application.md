# Adding an application

How the founder's code joins the cluster. An application lives in its own
repository and deploys itself, as its GitHub identity, through the
`manifest` chart published here. A third-party tool is a
service instead ([Add a service](add-a-service.md)).

> Before: [Boundary](../concepts/boundary.md), [Units](../concepts/units.md),
> [the deploy contract](../reference/deploy-contract.md). Next:
> [Add a check](add-a-check.md), [Release](release.md).

## Who does what

```mermaid
sequenceDiagram
  participant A as Application repository
  participant P as This repository (policy)
  participant F as Founder
  participant K as Cluster

  P->>K: grant the application its hosts (deployed first)
  F->>F: Infisical folder, GitHub environment
  A->>A: CI renders the manifest against the pinned chart
  A->>K: deploys as its GitHub OIDC identity
  K->>K: admission checks ownership, object shape and grants
```

The split is the point
([ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md),
[ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)):
the application owns its manifest and proves it in its own CI; the platform owns
what it grants; admission holds the line at deploy time.

## 1. In the application's repository

1. **Name it after the repository.** The application's one name is its
   release, image, namespace prefix, volume, data directory and Infisical
   folder. The form is `<brand>-<role>` (`signews-api`, `studio-os`).
2. **An image that starts the application and nothing else**: [the Dockerfile
   standard](../reference/dockerfile.md). A startup task (a migration) is the
   chart's, declared as `migrate`
   ([ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).
3. **`.infrastructure/manifest.yaml`**, `kind: Application`: the workload
   named like the application (its CI injects the image), its
   `environments`, each with `deploy: push` (every push to `main`) or
   `release` (a `v*` tag).
4. **`.infrastructure/telemetry/`**: its dashboards and alert rules, if any.
5. **A deploy workflow** that calls studio-actions' shared one, with
   `permissions: { contents: read, id-token: write }` and no secret. The
   chart version it renders is pinned in studio-actions (`chart.lock`).
6. **A README with an `## Alerts` section**, the runbook its checks link to.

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

## 2. In this repository

Everything the platform knows of an application is one entry of
`src/kubernetes/policy/applications.yaml`. Every line there is a grant,
reviewed like RBAC:

```yaml
applications:
  my-app:
    instances: {prod: release}
    routes:
      prod:
        tunnel: [my-app.jterrazz.com]
```

- **`instances`**: each environment the platform prepares a namespace for, and
  when it ships. It matches `deploy:` in the manifest.
- **`routes`**: the hosts it may answer for, by environment and entrance:
  `tunnel` for the internet, `websecure` for the tailnet. Nothing else stops one
  application from answering for another's name.
- **`quota`**: its share of memory and volumes, when the default is not enough.
- **`grants`** are given by application name. `records` lets the reader list
  Records. `checked-units` gives the prober network access to checked units.
  `gateway-mcp` projects a one-hour credential into the production reader. A
  consumer must also declare the gateway connection. Its account and permitted
  operations belong in the [MCP
  policy](../../src/kubernetes/services/ai/agentgateway/README.md).
- **`repository`**: only when a repository deploys an application named
  apart from it.
- **A private host** also needs one entry in
  `src/kubernetes/policy/private-routes.yaml`: what it answers to someone
  without access.
- **A Service it calls**: `consumes: [<service>]` renders only if that
  Service's `to` names the application. Add it in the Service's manifest,
  `make generate`, bump the chart, deploy, then move the application's pin.
  A contract whose `to` already says `applications` (`telemetry`) or names
  it needs nothing.

Merge and deploy this before the application's first deploy. Never a copy of
its manifest here: its own CI renders it against the pinned chart and checks
its hosts against the grants.

## 3. For the founder

- **Secrets**: create `/applications/<app>` in Infisical's
  `studio-infrastructure` project, in each environment the application
  deploys to, with the keys its workloads list.
- **GitHub**: an environment that deploys from `main` or a `v*` tag only.
  An environment with no branch policy lets any branch join the tailnet.
- **External monitoring**: a public application is worth a monitor of its
  own journey ([Connect alert monitors](connect-alert-monitors.md)).

## 4. Its data, if any

Before the first deploy of a **new** environment with storage, the platform
operator runs this from the infrastructure checkout on the cluster Mac, as the
account that owns `~/.local/share/studio-infrastructure`. Use the reviewed
manifest at the revision about to ship and the chart version pinned by
studio-actions. Keep CI idle.

```bash
make volumes APP=my-app ENVIRONMENT=prod \
  MANIFEST=../my-app/.infrastructure/manifest.yaml
```

The command renders the Application's Record locally, including environment
overrides. Each `storage.<volume>.path` is relative to the application's
environment. A dot means the volume name. Check the printed paths against
the intended mounts. The command checks the VM link, then creates the
directories on the Mac at mode 0700. OrbStack presents them to the pod as
its own files. The deployer needs no node access.

Only a fresh environment gets new directories. An existing namespace, PV
or environment directory makes this a verification pass. If a directory is
missing, stop and check the mount, migration and backups. Never use this
command for recovery or a rename. A new volume in a running environment
needs a planned storage change. Ordinary deploys keep `Directory` and fail
on missing data.

A workload with a volume deploys with `Recreate`: SQLite on one node takes
no second writer, so each deploy is a few seconds of 503 (measured at 15 to
17 s on signews-api), an outage the founder accepts.

## 5. The first deploy

Deploy the platform first. It creates each namespace from the instance
list, sets the repository, application and environment labels, enforces
restricted Pod Security and binds the repository there. The application
pipeline reads its namespace and binding, verifies the signed release
and installs it. Its Record appears in that namespace.

## Prove it

- The application's Deploy run is green, its manifest gate included.
- `kubectl get records -n <app>-<env>` shows its Record, and Studio OS shows the
  unit with its checks.
- `make test VANTAGE=auto` probes its routes; a public host resolves within
  seconds (external-dns writes the record off the route).
- Its dashboards sit in Grafana under `Applications/<app>`.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The manifest gate refuses a host | the host is not granted | add it to `policy/applications.yaml`, deploy the platform first |
| Admission denies the deploy | the release holds an object or a shape the manifest would not render | read the denial: it names the rule; never widen the policy to pass |
| `consumes` fails to render | the provider does not admit the application, or the pinned chart predates the consent | add the consent, publish, move the pin |
| The pod waits on its volume | the directory does not exist | inspect the share and restore missing data (step 4) |
| `InfisicalSecret` not `Ready` | the folder is missing in that environment | the founder creates it; staging and prod are separate |
| CI cannot join the tailnet | the GitHub environment or the Tailscale policy does not admit the ref | deploy from `main` or a `v*` tag |
