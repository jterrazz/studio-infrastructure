# ADR-036: The Infisical tree mirrors the repository

**Status:** Accepted
**Date:** 2026-12-15

Revised 2026-12-19: a Service selects its workload keys so deploy and founder credentials stay out of Kubernetes.

Revised 2026-12-16: the override table and its readers are gone, the deploy's list is `deploy-secrets.yml`, and the operator syncs a unit's whole folder.

The owner accepted it on 2026-12-15 ("accept them all").

Revised 2026-12-15: the folders are moved and the old ones deleted; the table is `{}`, and removing the code that reads it is in [TODO.md](../../TODO.md).

## Context

The Infisical project `studio-infrastructure` grew by accretion:
`/studio-infrastructure` held the three Cloudflare tokens, the Tailscale
pair and the backup key together, so cert-manager, external-dns and
cloudflared each read a folder that also held the key that decrypts every
backup. Services had folders under `/studio-infrastructure/<svc>`, two tools
had folders at the root (`/openknowledge`, `/agentgateway`), and so did the
applications (`/<app>`). A path was written by hand in each consumer.

## Decision

Three roots, one per responsibility, each folder derived from where its
reader lives in this repository:

```text
/host/                          the machine, read by Ansible alone
/services/<capability>/<svc>/   a platform service, read by its own unit alone
/applications/<app>/            an application, read by its own unit alone
```

- **Nobody writes a path.** A workload lists the keys it reads
  (`secrets: [KEY]`, `secretFiles`), and the operator syncs from the unit's
  derived folder into `<unit>-secrets`. Services select their declared keys.
- **A unit reads its own folder and no other.** For an Application the
  ownership policy enforces it, in the namespace's own environment (`prod` for
  a shared one); for a Service the chart derives it and nothing else names
  one.
- **The deploy's own secrets** stay one list, `infisical_secrets` in
  `group_vars/all/deploy-secrets.yml` ([ADR-015](015-deploy-secrets-are-fetched-once-by-ansible.md)),
  each entry at a derived path. cert-manager's DNS-01 token is under `/host`:
  the deploy writes it into a Secret before the operator that would sync it
  exists.
- **CI's registry accounts** stay in the project `studio-ci`, which CI reads
  over GitHub OIDC.
- **No folder is anywhere but its derived place.** The table that mapped each
  derived folder to where its keys were (`secrets-path-overrides.yaml`) went
  with the last folder move, and the code that read it with chart 3.0.0.

## Consequences

- The tree is code, not Infisical's: renaming a unit renames its folder, and
  the folder move is a step of that rename.
- The backup key leaves the folder the Cloudflare readers sync; no service
  syncs `/host`.
- `BACKUP_AGE_IDENTITY` is read by nothing but the drill and `--verify`, from
  the Mac.
- One key sits outside the tree by design: the registry pairs of `studio-ci`,
  a project of their own.
