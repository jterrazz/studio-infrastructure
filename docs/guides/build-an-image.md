# Build an image

A small container image that starts your application and does nothing else. The template
below fits any cluster that runs containers without root. Copy it, then read why each line
is there.

## Copy this

Three stages: one installs what runs in production, one builds, and the last keeps only the
result. This one is for a [Bun](https://bun.sh) application with a single `package.json`.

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

Beside it, a `.dockerignore` that refuses everything, then lets in what the build needs:

```gitignore
*
!package.json
!bun.lock
!tsconfig.json
!src/
```

### Change it for your application

| You have | Change |
| --- | --- |
| **Node** | build on `node:24-trixie-slim`, run on `gcr.io/distroless/nodejs24-debian13:nonroot`, start with `/nodejs/bin/node` |
| **A compiled binary** | run on `gcr.io/distroless/base-nossl-debian13:nonroot` |
| **A workspace** with several packages | copy every workspace `package.json`, then install with `--filter <member>` |

Build and run on the same Debian release. A native module compiled on another one may not
load.

## Why it looks like this

| Choice | Reason |
| --- | --- |
| **Three stages** | no compiler or development tool reaches production: less to attack, less to scan |
| **A distroless runtime** | it has no shell and no package manager. It keeps glibc, which prebuilt native modules expect |
| **`USER 1000:1000`**, in numbers | Kubernetes can check that a number is not root. It cannot check a name |
| **`ENTRYPOINT` as a list** | your application receives the stop signal itself. A shell or `npm start` can swallow it, and the container is then killed |
| **A `.dockerignore` that starts with `*`** | a new `.env` or key file stays out, even if nobody thought of it |
| **No `HEALTHCHECK`** | Kubernetes ignores it. Its own probes do the work |

Your application must handle `SIGTERM`: finish the current requests, close the database,
exit.

## Keep migrations out of the start command

If the image migrates its database, then starts, a failed migration looks like an application
that crashes in a loop. It also needs a shell, which this image does not have.

Here, the [manifest](../../src/kubernetes/charts/manifest/README.md) declares the migration:

```yaml
runtime:
  example-api:
    migrate: ["/usr/local/bin/bun", "node_modules/prisma/build/index.js", "migrate", "deploy"]
```

The platform runs it in the same image, before the application. If it fails, the new version
does not start, and the pod says `Init`. It runs at every start, so it must be safe to
repeat. [Why we chose this →](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)

On another cluster, an init container does the same.

## Three traps

- **A library is missing.** Distroless holds little beyond glibc. Prisma 6's engines, for
  example, also need OpenSSL, libgcc_s, zlib and zstd. Run `ldd` on the engine in the build
  stage to list them, then copy them from there.
- **The application cannot write.** Copied files belong to root. Use `COPY --chown=1000:1000`
  for a folder it must write to, and a volume for data. On this platform, an application's own
  files are read-only.
- **A tool downloads something at its first run.** Run it once in the build stage. In
  production it could not write the download.

## Try it before you ship

```sh
docker build -t my-app .
docker run --rm --name my-app --read-only -p 3000:3000 my-app
```

1. **It answers** on `http://localhost:3000`, with a read-only disk and no root.
2. **It stops cleanly.** In another terminal, `docker stop my-app` returns at once. If it
   takes ten seconds, the application ignored the signal and Docker killed it.
3. **It has no shell.** `docker run --rm --entrypoint sh my-app` fails.

The shared pipeline adds the labels and the build's provenance, so the Dockerfile does not.

## Next

- [Add an application](add-an-application.md): put this image online.
- [The manifest](../../src/kubernetes/charts/manifest/README.md): probes, volumes and secrets.
