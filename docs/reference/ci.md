# CI

The Main pipeline checks a commit before deploying it. The [test guide](../guides/test.md)
describes the contract the jobs verify.

| Workflow | Trigger | Work |
| --- | --- | --- |
| `main.yaml` | Push to main or manual run | Run Check and use its plan to decide whether to deploy the same commit. |
| `check.yaml` | Pull request, Main or a manual run with a base revision | Check the tree and rehearse the upgrade on k3d when needed. |
| `deploy.yaml` | Main or a manual run | Build images, run `platform.yml`, publish the manifest and verify the live cluster. |
| `images.yaml` | Deploy | Discover each `image/Dockerfile`, check its version and build, scan and push missing tags. |
| `watch.yaml` | Daily at 07:17 UTC, manual run or Deploy | Check routes and cluster state from the tailnet, then public access from the internet. |

The plan includes changes to `versions.yaml`, `src/ansible/`, `src/kubernetes/`,
`specs/` and the five workflows above. A manual run also exercises the platform.
A change confined to the manual runs the tree checks. The host layer runs
from the Mac through `make deploy`.
