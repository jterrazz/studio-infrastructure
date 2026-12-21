# Adding an application

How to put the founder's own code on the cluster. The application stays in its
own repository and deploys itself; this repository only grants it a place. For a
third-party tool, [add a service](../../src/kubernetes/services/README.md#add-a-service) instead.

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
   ([the rules](#the-image)). A migration is declared in the
   manifest as `migrate`, not run by the image.
3. **Write `.infrastructure/manifest.yaml`**, starting from
   [the complete example](../../README.md#the-one-file).

   The workload has the application's name, so CI knows where to put the image it
   built. `deploy: push` ships on every push to `main`, `deploy: release` on a
   `v*` tag.
4. **Add `.github/workflows/deploy.yaml`, under that exact name.** The API server refuses
   any other caller. It calls the shared `deploy.yaml` of
   [studio-actions](https://github.com/jterrazz/studio-actions) at a full commit, with
   `permissions: { contents: read, id-token: write }`, the application's name as
   `image-name`, and no secret.
5. **Provide `make build`, `make lint` and `make test`**, whatever the language. The
   pipeline runs them.
6. **Write a README with an `## Alerts` section**: the runbook its checks link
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

`instances` must match `deploy:` in the manifest. More memory, or a special right, is another line:
[what an application can be granted](../../src/kubernetes/policy/README.md#what-an-application-can-be-granted).

Two cases need more:

- **A private host** also needs a line in
  `src/kubernetes/policy/private-routes.yaml`: what it answers to someone without
  access.
- **A service it calls** must name it in its own `to`. Only `telemetry` is open to
  every application. For any other, `cli-proxy-api` included, add the name, publish a
  new chart version, then move the application's pin to it.

Merge and deploy this first. Never copy the application's manifest here.

## 3. For the founder

- **Infisical**: create `/applications/<app>` in `studio-infrastructure`, in each
  environment, with the keys the manifest lists.
- **GitHub**: create one environment per environment of the manifest, under the same name
  (`prod`), that deploys only from `main` or a `v*` tag.
  Without that rule, any branch could join the private network.
- **Better Stack**: add a monitor if the application is public
  ([Better Stack](../reference/outside.md#better-stack)).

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

## What the application gets

- **A namespace per environment**, created by the platform before the first release.
- **Addresses, without writing them.** `consumes: [telemetry]` or `[cli-proxy-api]` injects the
  address. Every service but telemetry must also name the application in its `to`
  ([Connections](../../src/kubernetes/charts/manifest/README.md#connections)).
- **Checks, a dashboard entry and alerts** from what its manifest declares
  ([Health](../../src/kubernetes/services/telemetry/README.md#health)).
- **A nightly export of its production data**, unless it declines it ([Data](../concepts/data.md)).
- **Early refusals.** Its own CI renders its manifest with the same chart before it builds anything.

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
| The chart is refused for its digest | the pinned version and digest do not match | correct the pin. A published version never changes |
| A renamed application finds no data | the new name is a second application | move its data first, then remove the old one |

## The image

The image starts the
application and does nothing else: the chart runs the rest, as uid 1000, with the probes, the
volumes and the migration the manifest declares
([ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).

| Rule | Why |
| --- | --- |
| **Three stages**: production dependencies, build, runtime | the final image holds no compiler and no development tool, so there is less to attack and to scan |
| **A distroless runtime** | no shell and no package manager. It has glibc, which prebuilt native modules expect |
| **`USER 1000:1000`**, as numbers | the identity the cluster runs it as, in a form Kubernetes can verify |
| **`ENTRYPOINT` in exec form**, without a shell or `npm start` | the application receives the stop signal itself. A wrapper swallows it, and the pod is killed after its delay. The application must handle `SIGTERM` |
| **No startup task** | a migration is `migrate:` in the manifest. If it fails, the new version waits, and the application does not crash in a loop |
| **An allow-list `.dockerignore`**: `*`, then `!` each input | no `.env`, `.git` or credential can slip into the image |
| **No `HEALTHCHECK`** | Kubernetes ignores it. The manifest declares the probes |

Runtime images: `oven/bun:<minor>-distroless`,
`gcr.io/distroless/nodejs<major>-debian13:nonroot`, or
`gcr.io/distroless/base-nossl-debian13:nonroot` for a binary. Build on the same Debian release, so
that a native module built there loads.

The OCI labels, the SBOM and the provenance are the build action's
(`studio-actions`), not the Dockerfile's.

### A template

A Bun app on a single `package.json`; a workspace member copies the workspace
manifests and installs with `--filter <member>`.

```dockerfile
# syntax=docker/dockerfile:1
FROM oven/bun:1.4 AS deps
WORKDIR /app
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile --production --ignore-scripts

FROM oven/bun:1.4 AS build
WORKDIR /app
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile
COPY . .
RUN bun run build

FROM oven/bun:1.4-distroless AS runtime
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
USER 1000:1000
ENV NODE_ENV=production PORT=3000
EXPOSE 3000
ENTRYPOINT ["/usr/local/bin/bun", "dist/index.js"]
```

```gitignore
*
!package.json
!bun.lock
!tsconfig.json
!src/
```

```yaml
# .infrastructure/manifest.yaml: the migration, as an argv
runtime:
  example-api:
    migrate: ["/usr/local/bin/bun", "node_modules/prisma/build/index.js", "migrate", "deploy"]
```

On Node, the runtime is `gcr.io/distroless/nodejs24-debian13:nonroot`, the
build stages `node:24-trixie-slim`, and the entrypoint starts with
`/nodejs/bin/node`.

### Traps

- **Native libraries.** Distroless carries glibc and little else. A prebuilt
  engine that links more (Prisma 6's engines link OpenSSL, libgcc_s, zlib,
  zstd) gets those libraries copied from a build stage of the same Debian
  release; `ldd` in that stage names them.
- **Writable paths.** The image's files belong to root unless copied with
  `--chown=1000:1000`. A process that writes beside its binary needs that
  directory owned by 1000; data belongs on the chart's `storage:` volume.
- **A tool that downloads on first run** (Prisma's engines) is run once in the
  build, or it tries to write into a `node_modules` it does not own.
