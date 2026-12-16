# Adding an application

How the founder's code joins the cluster. An application lives in its own
repository and deploys itself, as its GitHub identity, through the `manifest`
chart published here; what it owes and gets is
[the deploy contract](../reference/deploy-contract.md), every key
[the manifest reference](../reference/manifest.md).

## In the application's repository

1. **Name it after the repository**: the app's one name is its release, image,
   namespace, volume, data directory and Infisical folder. A repository that
   deploys an app of another name needs a pairing in the ownership policy, a
   grant reviewed like RBAC.
2. **An image that starts the app and nothing else**: [the Dockerfile
   standard](../reference/dockerfile.md).
3. **`.infrastructure/manifest.yaml`**, `kind: Application`: the workload
   named like the app (its CI injects the image), its `environments`, each with
   `deploy: push` (every push to main) or `release` (a `v*` tag), or
   `scope: shared` and a root `deploy` for one release every environment calls.
4. **`.infrastructure/telemetry/`**: its dashboards (`service.json`,
   `business.json`) and alert rules, if any.
5. **A deploy workflow** that calls studio-actions' shared one, with
   `permissions: { contents: read, id-token: write }` and no secret. The
   chart version it renders is pinned in studio-actions (`scripts/chart.sh`).

```yaml
apiVersion: studio.jterrazz.com/v2
kind: Application
identity: { name: my-app, title: My app, description: What it is, in one sentence. }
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

## In this repository

Most applications need nothing here; what does:

- **A host.** The ownership policy admits a route only for a host granted to
  the app: add it to `applicationHosts` in
  `src/kubernetes/charts/cluster/values.yaml`, merged and deployed before the
  application's first deploy.
- **A Service it calls.** `consumes: [<service>]` renders only if that
  Service's `to` names the application: add it there, regenerate the catalog
  (`make generate`), bump the chart's version, deploy, then move the
  application's pin. A capability (`telemetry`, `intelligence`) whose `to`
  already says `applications`, or names it, needs nothing.
- **A grant.** `records` and `checked-units` are given by name in
  `charts/manifest/files/grants.yaml` to the portal and the prober alone.
- **A repository named apart from its app.** An app is named after its
  repository; a repository that deploys an app of another name is paired with
  it in `repositoryApplications`, `src/kubernetes/charts/cluster/values.yaml`.

Never a copy of the manifest: the application's own CI renders it against the
pinned chart and checks its hosts against `applicationHosts`
([ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

## For the founder

- **Secrets**: create `/applications/<app>` in Infisical's
  `studio-infrastructure` project, in each environment the app deploys to
  (`prod` alone for a shared app), with the keys its workloads list.
- **GitHub**: an environment that deploys from `main` or a `v*` tag only; an
  environment with no branch policy lets any branch join the tailnet.

## The first deploy

It creates the namespace (`<app>-<env>`, or `<app>`), labels it with its
repository, binds the app's identity inside it, and installs the release. An
application's volume is `DirectoryOrCreate`: its directory,
`/var/lib/k8s-data/<app>-<env>/<path>`, is created on the first deploy. Its
Record appears in its namespace, and the portal shows it.
