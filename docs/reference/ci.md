# CI

Four workflows, one per intent: what triggers each and what it does. What the
checks inside them prove is [Test](../guides/test.md).

| Workflow      | Trigger                                                               | Does                                                                                                                                                                                                                      |
| ------------- | --------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `check.yaml`  | a pull request, a push to main, or manual (`base`)            | the tree-side checks (shellcheck and the script tests, ansible-lint and syntax checks, kubeconform, both charts against their fixtures, helm-unittest, the catalog, `helmfile template`, gitleaks, `make check-docs`, the specs project's check), then the Upgrade test when its Plan says the change can move the platform: a k3d cluster deployed from the base tree, upgraded with this one, then `specs/specs/{cluster,admission}` against it |
| `deploy.yaml` | a successful Check of a push to main whose Upgrade test passed, or manual | calls `images.yaml`, runs `platform.yml` over the tailnet (which publishes the `manifest` chart), the host specs over the same SSH connection, then Verify: the jobs of `watch.yaml`                                     |
| `images.yaml` | called by Deploy                                                      | for each unit whose folder holds `upstream/Dockerfile`: checks the manifest's tag names the Dockerfile's version, then builds, scans and pushes it unless that tag is already published                                 |
| `watch.yaml`  | daily at 07:17 UTC, manual, or called by Deploy as its Verify         | the platform contract against the live cluster, from the tailnet and from the internet                                                                                                                                    |

The Check's Plan decides whether a change can move the platform: it can when
it touches `versions.yaml`, `src/ansible/`, `src/kubernetes/` (every manifest, dashboard and
rule included), `specs/` or `check.yaml`, and a manual run always can. A change
elsewhere (the manual, the scripts, another workflow) passes its checks,
merges and deploys nothing. CI never runs the host layer: that is
`make deploy` from the Mac.
