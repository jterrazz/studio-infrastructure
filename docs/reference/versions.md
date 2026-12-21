# Versions

Every tool the repository installs to check, deploy or run itself, at its
pinned version. For someone upgrading a tool, or explaining why a local run
and CI disagree. Why every gate pins what it runs is
[ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md).

Source: `versions.yaml` at the repository root, and each chart's
`Chart.yaml`.

The version of what runs on the cluster is not here: a service's image or
upstream chart is pinned in its own manifest and listed by `make -s generate
VIEW=services`.

## Tools

The GitHub App stays installed across repositories. This repository
[disables Renovate](https://docs.renovatebot.com/configuration-options/#enabled)
in `renovate.json` so updates stay manual.

`tools/checks/toolchain.sh` checks the archives marked `pinned by digest` on
Linux arm64. A human or an agent updates tool versions manually in
`versions.yaml`, verifies the new archive digests against upstream and
runs `make generate` and `make check`. The last step includes
`make check-versions`, which rejects stale pip and Galaxy requirements.

Read [the tool pins and checksums](../../versions.yaml) or run `yq .tools
versions.yaml`.

Two pins carry a warning in the source:

- **k3s** never skips a minor, and the Traefik it bundles is reviewed in the
  same change ([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)).
- **helm** is the one version shared with studio-actions, which packages and
  pulls the manifest chart with it ([Pairs to keep
  equal](outside.md#pairs-to-keep-equal)).

## Ansible collections

Read `yq .collections versions.yaml` for the upstream repositories and commits.

## Charts of this repository

See [cluster](../../src/kubernetes/charts/cluster/Chart.yaml) and
[manifest](../../src/kubernetes/charts/manifest/Chart.yaml).

Every published version of the manifest chart is one append-only line of
`src/kubernetes/charts/manifest.digests`, with the digest an application
verifies before it installs ([Release](../guides/release.md)).
