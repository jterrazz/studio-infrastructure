# ADR-036: The Infisical tree mirrors the repository

**Status:** Accepted
**Date:** 2026-12-15

## Context

Infisical is the hosted vault that holds the estate's secrets. Its project
`studio-infrastructure` had grown without a plan.

- **One folder mixed everything.** `/studio-infrastructure` held the three
  Cloudflare tokens, the Tailscale pair and the backup key. So cert-manager,
  external-dns and cloudflared each read a folder that also held the key that
  decrypts every backup.
- **Folders followed no rule.** Services were under `/studio-infrastructure/<svc>`;
  two tools (`/openknowledge`, `/agentgateway`) and the applications (`/<app>`) were
  at the root.
- **Each consumer wrote its path by hand.**

## Decision

The vault has the same tree as the repository. A folder is derived from where its
reader lives, under three roots, one per responsibility.

```text
/host/                          the machine and cross-unit deployment
/services/<capability>/<svc>/   a platform service, read by its own unit alone
/applications/<app>/            an application, read by its own unit alone
```

- **Nobody writes a path.** A workload lists the keys it reads (`secrets: [KEY]`,
  `secretFiles`). The operator syncs them from the unit's derived folder into
  `<unit>-secrets`. Services select their declared keys.
- **A unit reads its own folder and no other.** For an application the ownership
  policy enforces it, in the namespace's own environment (`prod` for a shared one).
  For a service the chart derives it, and nothing else names one.
- **The deploy's own secrets stay one list**, `infisical_secrets` in
  `group_vars/all/deploy-secrets.yml`
  ([ADR-015](015-deploy-secrets-are-fetched-once-by-ansible.md)), each at a derived
  path. The deploy reads the DNS-01 token from cert-manager's folder, before the
  operator exists.
- **CI's registry accounts stay in the project `studio-ci`**, which CI reads over
  GitHub OIDC.
- **No folder is anywhere but its derived place.** A table once mapped each derived
  folder to where its keys really were (`secrets-path-overrides.yaml`). It went with
  the last folder move, and the code that read it with chart 3.0.0.

## Consequences

- **Renaming a unit renames its folder.** The tree lives in our code, not in
  Infisical, so moving the folder is a step of that rename.
- **The backup key is out of the Cloudflare readers' folder.** No service syncs
  `/host`. Only the restore drill and `--verify` read `BACKUP_AGE_IDENTITY`, from
  the Mac.
- **One set of keys is outside the tree by design**: the registry pairs of
  `studio-ci`, a project of their own.

## Revisions

Revised 2026-12-19: a Service selects its workload keys so deploy and founder credentials stay out of Kubernetes.

Revised 2026-12-16: the override table and its readers are gone, the deploy's list is `deploy-secrets.yml`, and the operator syncs a unit's whole folder.

The owner accepted it on 2026-12-15 ("accept them all").

The folder move on 2026-12-15 left the override table empty. Chart 3.0.0 removed its readers.
