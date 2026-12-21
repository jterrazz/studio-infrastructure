# Versions

Where each version is pinned, and how to change one. Everything is pinned, so that nothing
changes on a day nobody chose
([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).

| What | Pinned in | Read it with |
| --- | --- | --- |
| The tools, k3s included | [`versions.yaml`](../../versions.yaml), with their digests | `yq .tools versions.yaml` |
| The Ansible collections | `versions.yaml` | `yq .collections versions.yaml` |
| A service's image or chart | its own `manifest.yaml` | `make -s generate VIEW=services` |
| The published chart | its `Chart.yaml`, and one line per version in `src/kubernetes/charts/manifest.digests` | |

## Change a tool

1. Edit `versions.yaml`, and check the new digest against the publisher's.
2. Run `make generate`, which refreshes the files derived from it.
3. Run `make check`, which refuses a stale one.

Renovate is disabled here, so upgrades are made by hand, in groups tested together.

Two tools need care:

- **k3s** never skips a minor version, and brings its own Traefik: review both in the same
  change ([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)).
- **helm** must match the one studio-actions uses. Two versions could give one chart two
  digests ([Pairs to keep equal](outside.md#pairs-to-keep-equal)).
