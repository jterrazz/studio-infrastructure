# ADR-009: One helmfile declares every platform release, applied in four passes

**Status:** Accepted
**Date:** 2026-08-30

## Context

Platform releases used to be hand-written `helm upgrade --install` tasks in
Ansible, each with its chart name, version and values path, plus a
`helm repo add` list, a preview script and dependency update rules repeating the same
facts. A release could be declared in one place and pinned in another, and
nothing rendered the whole set before a deploy touched the cluster.

## Decision

`src/kubernetes/helmfile.yaml.gotmpl` is the only place every platform release
is assembled, and it lists none: it reads each
`services/<capability>/<service>/manifest.yaml` and derives the release name
(the folder), the namespace (`<capability>-<service>`), the chart (`charts/manifest`,
plus the upstream chart a manifest's `runtime.chart` pins) and the chart
repositories. The host level is one more unit, `host/manifest.yaml`, of kind
`Host`, released as `host` in the namespace `host`. Ansible holds no chart
fact; it applies the file on the node, and `make diff-live` reads it from the Mac.

- **It lives in `src/kubernetes/`**, because the node only ever receives that
  subtree (staged to `/tmp/k8s-manifests`) and every path in it is relative.
- **The `.gotmpl` suffix is load-bearing**: helmfile 1.x renders the state
  file as a Go template only when the extension says so, and one value comes
  from the environment at parse time through `requiredEnv`: `NODE_NAME`, the
  hostPath PV's nodeAffinity target (Ansible passes the inventory host, the
  Makefile the VM name, so the file names no machine). No secret crosses the
  environment: a release reads its own from the Secret its unit syncs.
- **Passes in dependency order**, selected by a `pass:` label.
  `pass: cluster` first (the namespaces, baselines, RBAC and admission), then
  `pass: operators`
  (cert-manager and the Infisical operator, whose CRDs later passes apply),
  after the three Secrets Infisical cannot provide and before the
  ClusterIssuers; `pass: claims` second (the `<service>-manifest` releases
  beside an upstream chart: PVs, PVCs, IngressRoutes and InfisicalSecrets
  that the upstream chart mounts and reads by name);
  then an unselected pass, so a release with no `pass:` label is still applied.
  Redeploying one release is `helmfile apply -l name=<release>`, not an
  Ansible tag.
- **Namespaces are never created by helm**: the helmfile derives them from
  the service folders, with the Pod Security level `policy/cluster.yaml` sets,
  the `cluster` chart renders them with their labels, and helm's
  `--create-namespace` would win the race with an unlabelled one.
- **A pass is done only when no release is failed.** helm-diff compares with
  the LAST revision, failed or not, so a retry of a failed release sees no
  difference, skips it and exits 0 while the old objects run (2026-10-24:
  grafana stuck on revision 23 behind an immutable roleRef, two deploys
  green). Each pass asserts `helm list -A --failed` is empty; the fix is the
  recorded error, then `helmfile sync -l name=<release>`, which does not diff.
  `--detailed-exitcode` maps "changed and synced" to Ansible's `changed`, and
  the diff stays in the log with secrets redacted.
- **The tools are pinned once, in `versions.yaml`, and checked by version**:
  helm, helm-diff (not optional: `helmfile apply` is diff-then-sync) and
  helmfile. The node and CI verify downloaded archives against the
  checksums in that file.
- **Helm 4 since 2026-09-19.** Checked before moving: helm-diff 3.15.10+ and
  helmfile 1.4+ speak its flags, helm-unittest embeds its own renderer (the
  snapshots did not move), server-side apply is the default only for releases
  installed under it, and the legacy plugin ABI still loads. CI installs the packaged unittest plugin and the node
  installs the packaged diff plugin. The Mac preview can still install
  helm-diff from the pinned Git tag.

## Consequences

- Adding a platform service is adding its folder ([Add a service](../guides/add-a-service.md)).
- The release name and namespace are the identity of live data, and both
  derive from the folder's two names: renaming either creates a new release
  and orphans the hostPath PV the old one bound.
- CI renders the whole file on every change, so a bad version or a dangling
  `needs:` fails before a deploy rather than halfway through one.
- `deploy.yaml` runs the same play, so it never assumes the host
  layer ran in the same invocation.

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
