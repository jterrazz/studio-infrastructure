# ADR-014: The registry is Zot, and collects its own garbage

**Status:** Accepted
**Date:** 2026-10-24

## Context

The private registry, `registry.internal.jterrazz.com`, receives every
application's images and serves every pod's. Each push moves `:latest` to a new
manifest and leaves the old one untagged, still holding its layers. On 2026-09-23
the former registry, distribution, held 796 manifests for 10 tags, and 14G.

distribution deletes nothing by itself. Collecting needed a scheduled
`registry garbage-collect --delete-untagged`, and that job needed four
workarounds:

- its in-memory cache turned off. With it on, a deleted layer stays "present", and
  the next push that reuses it writes a tag nobody can pull (distribution#1803);
- a guard against collecting during an upload. Read-only mode crashed 3.1.1 at
  boot;
- a dry run, verified again before every image upgrade;
- an alert for when the job stopped.

Since 2026-10-24 every application also deploys by digest (`deploy-app` in
studio-actions), so a running workload may reference a manifest that no longer has
a tag.

## Decision

The registry is **Zot** (`ghcr.io/project-zot/zot`), which has garbage collection
and retention built in. Its settings are in
`src/kubernetes/services/registry/zot/upstream/config.json`.

- **It collects every 6 hours**, with a delay of 1 hour. An untagged manifest and
  what refers to it (attestations, SBOMs) go 24 hours after losing the tag.
- **`compat: ["docker2s2"]` keeps Docker manifests byte-identical**, so a digest
  never changes on its way in.
- **`dedupe` is on**: a layer pushed by two applications is stored once.
- **Two accounts, by htpasswd**, in the Secret `registry-auth`, which
  `roles/platform_bootstrap/tasks/main.yml` generates from the `studio-ci`
  project in Infisical. Anonymous users get nothing.
  - The push account (`REGISTRY_PUSH_*`) is CI's. Its rotation overlaps two names
    ([Rotate a credential](../guides/rotate-a-credential.md)).
  - The pull account (`REGISTRY_PULL_*`) may only read. Every namespace's pull
    secret is built from it.
- **Probes are Zot's own**, `/readyz` and `/livez`, since `/v2/` answers 401.

### Which images are kept

[studio-actions #46](https://github.com/jterrazz/studio-actions/pull/46) turns
tags into digests across every environment before it deletes. It protects each
digest a Deployment or ReplicaSet references, and the last two verified releases
of each environment. An incomplete inventory stops it. Zot handles the untagged
manifests that remain, on its own schedule.

### How the move was made

A temporary Zot on the node, bound to 127.0.0.1, filled the new volume with
`regctl image copy`: 7 repositories, 42 tags, no failure, digests preserved, and
every digest a running pod used was present. The `registry` release was then
upgraded in place. Zot needed 1.2G, where distribution held 13G.

## Consequences

- No separate collection job is needed.
- Staging and production move independently. If the deletion warns, check the
  rollback digests in Zot before attempting a rollback. An image cached on the
  node does not prove the registry still serves it.
- distribution's data and volume were deleted on 2026-10-25, a day after the move.
  There is no way back to it.
- A leaked pull secret, from any `registry-credentials`, can read images. It can
  never push or delete one.

## Revisions

Revised 2026-12-20 to record how application deployments protect rollback images before pruning.

Revised 2026-12-16: the htpasswd is written by the `bootstrap` role from the `REGISTRY_PUSH_*` and `REGISTRY_PULL_*` pairs.

Revised 2026-12-15: the unit is `registry/zot`, and `charts/**` is read and create, never update: a published chart version is final ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Rewritten on 2026-10-24 when Zot replaced distribution. The distribution-era
record (a weekly `registry-gc` CronJob, the blob-descriptor cache turned off,
a boot panic on the read-only key) is in git history before commit 26ff18c.
