# Registry

`registry.internal.jterrazz.com`, the in-house OCI registry (Zot): every application's
image, the images this repository builds, and the `manifest` chart.

## Why it is here

Images and the chart stay on the machine that runs them, reachable from the tailnet and
from the node's containerd, with no third-party pull limit and no public exposure.
It collects its own garbage
([ADR-014](../../../../../docs/decisions/014-the-registry-collects-its-own-garbage.md)).

## Boundaries

- Reads: every authenticated user, kubelet included (the read-only account is the pull
  Secret of every namespace). Writes: the push account's two rotation names alone,
  `deploy` and `deploy-next`.
- `charts/**` is read and create, never update or delete: a published chart version is
  final. `charts/app` is frozen as last published, for spwn-web.
- It does not stop one repository pushing over another's image: one push account serves
  them all.
- Its volume is `backup: none`: every image is rebuilt from its repository.

## Not in code

- `registry-auth` (the htpasswd) is written by `roles/releases` from the two accounts in
  Infisical `studio-ci`. Rotating them is
  [Operate](../../../../../docs/guides/operate.md#rotating-the-registry-password).
- The data directory keeps the unit's old name, `/srv/studio/volumes/services/registry/zot/data`.

## Alerts

Check readiness, writable storage and network access. The authenticated API must
challenge an anonymous request. Verify the expected 401 and the next image pull.
Avoid retrying a release while the registry is unreachable.
