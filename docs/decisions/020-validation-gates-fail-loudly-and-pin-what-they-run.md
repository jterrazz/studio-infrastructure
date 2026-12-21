# ADR-020: Validation gates fail loudly and pin what they run

**Status:** Accepted
**Date:** 2026-10-24

## Context

A push to `main` can deploy, so whatever reaches `main` unchecked reaches the
cluster. The checks themselves are fragile: hosted runners whose images drift,
third-party schema catalogs that lag, tools downloaded as the job runs. A check
that skips what it cannot judge, or runs whatever the image happens to ship, turns
green without proving anything.

## Decision

Every check fails when it cannot do its job, and runs tools at pinned versions.

- **`check.yaml` runs on pull requests and on every push to `main`.** A direct
  push or an administrator's bypass would otherwise deploy unchecked. On `main` it
  is the first job of `main.yaml`, and Deploy `needs` it.
- **It cancels only a stale run of a pull request.** Deploy starts from a push's
  run, so that one is never cancelled, and neither is a deploy.

### Fail on the unknown

- **kubeconform, which validates objects, needs a schema for every kind.** It
  tries our own copies first, in
  `src/kubernetes/charts/manifest/ci/kubeconform/`, then the core kinds, then the
  datreeio catalog. Ours cover types whose catalog copy lags. Today that is the
  InfisicalSecret, whose catalog copy required the deprecated `resyncInterval` and
  rejected `syncConfig`.
- **It never uses `-ignore-missing-schemas`.** A new kind without a schema fails
  until someone updates the list.
- **helm-unittest runs with `--strict`**, so a misspelled assertion is an error,
  not a test that never runs.
- **ansible-lint gets its config with `-c`.** It searches upward from the working
  directory, and would otherwise ignore `src/ansible/.ansible-lint` without a word.

### Pin what runs

- **Tools have a digest where one exists.** kubeconform and gitleaks are checked
  against a sha256, so a release published again under the same tag cannot run.
  helm-unittest is pinned by archive and digest, and embeds its own renderer: that
  keeps snapshots identical on a laptop and in CI.
- **Python must support ansible-core** and the compiled dependencies of
  ansible-lint. **Node is pinned to a major**, because the runner image's npm
  crashed inside `npm exec` the first time the docs job ran.
- **The content check is a pinned `@jterrazz/typescript`**, since an unpinned
  release would turn a green tree red the day it added a rule. It is called with
  `--package` and the command's name. The short form makes npm guess `typescript`,
  which collides with one of the package's dependencies and died on the runner
  with `edgesOut`.
- **Ansible collections are exact versions.** A `>=` lets a clean runner and a
  laptop resolve different ones.
- **They come from their GitHub tags, not Galaxy**, which answered HTTP 500 to
  every download for hours on 2026-10-24 and took Validate and Deploy Platform
  down. A git source resolves no dependencies, so community.general's one
  dependency is pinned by hand.

### Test what will be applied

- **CI renders with the node's versions** of Helm, helmfile and helm-unittest,
  from `versions.yaml`. Rendering the whole helmfile catches a bad chart version, a
  moved values file or a broken `needs:` before any release is upgraded.
- **Each chart is linted and rendered with its `ci/test-values.yaml`**, since
  default values render almost nothing. kubeconform proves only that an object is
  valid. helm-unittest asserts what the templates computed: a heap cap, an escaped
  dockerconfigjson, the address list an `access:` value selects.
- **Raw manifests among the values files are found by a top-level `apiVersion:`**,
  never by a list.

### The one deliberate limit

gitleaks scans the files, not the history (`--no-git`). The history predates any
care for secrets and holds credentials since rotated, so scanning it would fail
forever. The two remedies, rewriting the history or keeping a baseline of old
findings, were ruled out.

- **The gate stops new secrets.** `--redact` keeps a real finding out of a public
  log.
- **No credential pattern is exempt.** A fixture that triggered a rule was
  rewritten into something obviously not secret (the chart fixture's registry
  credentials, assertions that decode and match). That also keeps GitHub's scanner
  quiet.
- **`.gitleaks.toml` excludes only** ignored local reports and the Ansible
  collection cache.

## Consequences

- A laptop needs the same tools as CI. A missing one fails its make target.
- A new kind, a lagging schema or a tool upgrade is a red build first, then a
  reviewed change.
- Credentials already in the history stay there. Rotation made them harmless, not
  scanning.

## Revisions

Revised 2026-12-16: the tool pins now live in `versions.yaml`; local and hosted checks use the same required make targets; one `main.yaml` pipeline runs Check, then Deploy, for a push to main; `.gitleaks.toml` exists, for two ignored report directories alone.

Revised 2026-12-15: the vendored schemas sit with the chart they judge, with the Record's generated from its CRD ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Written 2026-10-24 from the comments in `.github/workflows/validate.yaml`,
`deploy-platform.yaml` and the `Makefile` that this record replaces.
