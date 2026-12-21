# ADR-009: One helmfile declares every platform release, applied in four passes

**Status:** Accepted
**Date:** 2026-08-30

## Context

Platform releases were once `helm upgrade --install` tasks written by hand in
Ansible, each with its chart, version and values. A list of chart repositories, a
preview script and update rules repeated the same facts. A release could be
declared in one place and pinned in another, and nothing rendered the whole set
before a deploy touched the cluster.

## Decision

One file, `src/kubernetes/helmfile.yaml.gotmpl`, assembles every platform
release, and it lists none. It reads each
`services/<capability>/<service>/manifest.yaml` and derives the rest.

- **What it derives**: the release name (the folder), the namespace
  (`<capability>-<service>`), the chart (`charts/manifest`, plus the upstream
  chart a manifest pins in `runtime.chart`) and the chart repositories. The host
  is one more unit, `host/manifest.yaml`, released as `host` in the namespace
  `host`.
- **Ansible holds no fact about a chart.** It applies the file on the node, and
  `make diff-live` reads it from the Mac.
- **It lives in `src/kubernetes/`**, because the node receives only that folder
  (staged to `/tmp/k8s-manifests`), and every path in the file is relative.
- **The `.gotmpl` suffix matters.** Helmfile 1.x renders the file as a template
  only with that extension.
- **One value comes from the environment, `NODE_NAME`**, the node each volume is
  tied to. Ansible passes the inventory host and the Makefile the machine's name,
  so the file names no machine. No secret takes this road: a release reads its
  own from the Secret its unit syncs.

### Four passes

A `pass:` label sets the order, so each release finds what it needs.

1. **`cluster`**: the namespaces, baseline policies, permissions and admission.
2. **`operators`**: cert-manager and the Infisical operator, whose resource types
   later passes use. It runs after the three Secrets Infisical cannot provide,
   and before the ClusterIssuers.
3. **`claims`**: the `<service>-manifest` releases beside an upstream chart. They
   hold the volumes, claims, routes and InfisicalSecrets that the chart mounts and
   reads by name.
4. **Everything**, with no selection, so a release without a label is still
   applied.

To redeploy one release, run `helmfile apply -l name=<release>`, not an Ansible
tag.

### Rules

- **Helm never creates a namespace.** The helmfile derives them from the folders,
  with the Pod Security level of `policy/cluster.yaml`, and the `cluster` chart
  renders them with their labels. Helm's `--create-namespace` would win the race
  with one that has none.
- **A pass ends only when no release is failed.** helm-diff compares with the last
  revision, even a failed one. A retry then sees no difference, skips the release
  and succeeds while the old objects run. On 2026-10-24 Grafana was stuck this way
  on revision 23, behind an immutable `roleRef`, through two green deploys.
- **Each pass therefore checks that `helm list -A --failed` is empty.** To repair
  one, fix the recorded error, then run `helmfile sync -l name=<release>`, which
  does not compare.
- **The log shows the diff, with secrets hidden.** `--detailed-exitcode` tells
  Ansible that something changed.
- **`versions.yaml` pins helm, helm-diff and helmfile once.** helm-diff is not
  optional, since `helmfile apply` compares, then syncs. The node and CI check
  downloaded archives against the file's checksums.
- **Helm 4 since 2026-09-19.** Checked before the move: helm-diff 3.15.10+ and
  helmfile 1.4+ speak its flags; helm-unittest embeds its own renderer, and the
  snapshots did not move; server-side apply is the default only for releases
  installed under it; old plugins still load. CI installs the packaged unittest
  plugin and the node the packaged diff plugin. The Mac preview can still install
  helm-diff from its pinned Git tag.

## Consequences

- Adding a platform service is adding its folder
  ([Add a service](../../src/kubernetes/services/README.md#add-a-service)).
- A release's name and namespace are the identity of its live data, and both come
  from the folder. Renaming one creates a new release and orphans the volume the
  old one bound.
- CI renders the whole file on every change. A bad version or a broken `needs:`
  fails before a deploy, not halfway through one.
- `deploy.yaml` runs the same play, so that play never assumes the host layer ran
  just before.

## Revisions

Revised 2026-12-18. The tool pins live in `versions.yaml`; a service's namespace is `<capability>-<service>`, the host unit is derived beside the services, the namespaces come from the tree and `policy/cluster.yaml`, and the helmfile reads no secret from the environment.

Revised 2026-12-17. A human or agent now updates chart pins directly in each manifest.

Revised 2026-10-25: the passes are selected by `pass: operators | claims`, no
longer `tier:`, which names the namespace label alone. Later that day a
`pass: cluster` went first: the `cluster` release owns the namespaces, and the
bootstrap Secrets need them to exist on a repave.

Revised 2026-12-15: the helmfile derives every release from the folders
`services/<capability>/<service>/manifest.yaml` and names none; the `claims`
pass applies the `<service>-manifest` releases ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Written 2026-10-24 from the comments in `src/kubernetes/helmfile.yaml.gotmpl`,
`src/ansible/roles/platform/` and `group_vars` (commit 4b69385, and the Helm 4
move of 2026-09-19) that this record replaces.
