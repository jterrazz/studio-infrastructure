# ADR-030: An image runs the app, and the chart runs its startup task

**Status:** Accepted
**Date:** 2026-10-29

## Context

Applications with a database migrated it from their image's start command.
signews-api ran `npm start`, whose script chained `prisma migrate deploy` before
`node`. studio-console ran a `sh -c` that created the database directory,
migrated, then started Bun.

Three problems followed.

- **Both need a shell and a package manager in the runtime image.** Most of the
  fleet's HIGH security findings came from there: the npm that Alpine and Node
  images embed.
- **A failed migration looked like something else**: an application crashing in a
  loop.
- **A distroless image cannot run either form**, since it has no shell.

## Decision

An image starts the application and nothing else. The chart runs the startup
task, before the application and in the same image.

1. **`runtime.<workload>.migrate` is the startup task.** It is an argument list
   that the manifest chart runs as the pod's one init container, `migrate`. It
   uses the workload's image, variables, secrets, volumes, security context and
   resources. The list becomes the container's `command`, so no shell is involved.
   Empty, the default, renders nothing. An environment's list replaces the base
   one.
2. **The image follows [the Dockerfile standard](../guides/add-an-application.md#the-image)**:
   three stages, a distroless runtime, `USER 1000:1000`, an exec-form
   `ENTRYPOINT`, an allowlist `.dockerignore` and no `HEALTHCHECK`.

**Rejected: a Job run by a pre-upgrade hook.** It would keep the old version
serving during a failed migration. But it puts a second writer beside the old pod,
and on a first install the hook runs before the secrets exist.

## Consequences

- **A failed migration holds the new pod in `Init`.** A rolling update never cuts
  over to it. An application with storage uses Recreate, so its old pod has already
  stopped: it is down until the deploy times out and `--rollback-on-failure`
  restores the previous release.
- **The migration runs at every pod start**, so it must be safe to repeat.
  `prisma migrate deploy` is.
- **An image may lack a library that a prebuilt engine links.** It copies it from a
  build stage of the same Debian release. Prisma 6's engines are the one case
  today.

## Revisions

Revised 2026-12-16: the key is `runtime.<workload>.migrate` of the manifest ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)); it was `spec.migrate` of the app chart.

The owner accepted it on 2026-11-01 ("ok").
