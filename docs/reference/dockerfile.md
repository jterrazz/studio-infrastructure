# The Dockerfile standard

How to build an application's image so that the cluster runs it as it is. The image starts the
application and does nothing else: the chart runs the rest, as uid 1000, with the probes, the
volumes and the migration the manifest declares
([ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).

This is for applications. A service that builds its image here explains its own choices in its
README.

## The rules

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

## The template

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

## Traps

- **Native libraries.** Distroless carries glibc and little else. A prebuilt
  engine that links more (Prisma 6's engines link OpenSSL, libgcc_s, zlib,
  zstd) gets those libraries copied from a build stage of the same Debian
  release; `ldd` in that stage names them.
- **Writable paths.** The image's files belong to root unless copied with
  `--chown=1000:1000`. A process that writes beside its binary needs that
  directory owned by 1000; data belongs on the chart's `storage:` volume.
- **A tool that downloads on first run** (Prisma's engines) is run once in the
  build, or it tries to write into a `node_modules` it does not own.
