# Secrets

No secret is in this repository, and no secret is copied by hand into the
cluster. Infisical holds them in a tree that mirrors the repository, and each
unit receives its own folder and nothing else. This page explains the tree,
the three ways a secret travels, and the one secret that cannot be
regenerated.

> **For:** anyone adding a secret to a unit, rotating one, or wondering who
> can read what. **Before:** [Units](units.md), [Names](names.md). **Next:**
> the [secrets reference](../reference/secrets.md) for every key,
> [Rotate a credential](../guides/rotate-a-credential.md).

## Why it exists in this form

Before the restructure, Infisical folders were named after applications and
old namespaces in no particular order, and a manifest had to spell the path
it read. A path spelled by its reader can be spelled wrong, or pointed at
someone else's folder. Now the folder is derived from what the unit is, and
the cluster refuses a unit that asks for any other
([ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md)).

## The tree

```text
Infisical project studio-infrastructure
  /host                                the node's own: tailnet, edge policy, the backup key
  /services/<capability>/<service>     one service's
  /applications/<app>                  one application's, per environment
Infisical project studio-ci
  /                                    the registry accounts and CI warning webhook
```

Reserve `/host` for the node and deployment machinery when no single unit
owns the key. A key for one Service belongs in `/services/<capability>/<service>`,
and one for an Application in `/applications/<app>`, even when the deploy or a
person uses it. Tunnel administration follows cloudflared. The edge policy
covers all public zones and stays in `/host`.

`make check-names` (part of `make check`) compares deploy paths and Service
keys with `infisical_host_keys` in `deploy-secrets.yml`. With an authenticated
Infisical CLI it also checks the live folder. Every deploy enforces the same
list on the controller before assigning credentials.

A unit lists the **keys** it reads (`runtime.<workload>.secrets`), never the
folder. Moving a unit in the repository moves its folder. A second project,
`studio-ci`, exists because application CI reads it with a federated GitHub
identity, and a separate project is the cleanest boundary for an identity
that comes from outside.

## Three ways a secret travels

```mermaid
flowchart LR
  inf[("Infisical")]

  inf -- "1. fetched once by Ansible" --> deploy["The deploy<br/>(Mac or CI runner)"]
  deploy --> boot["Bootstrap Secrets:<br/>operator credentials,<br/>cert-manager token, registry auth"]

  inf -- "2. synced by the operator" --> sec["<unit>-secrets<br/>in the unit's namespace"]
  sec --> pod["The unit's pods"]

  inf -- "3. read over GitHub OIDC" --> appci["CI jobs<br/>registry push account or warning webhook"]
```

1. **Fetched by the deploy.** A few secrets are needed before the operator
   exists, or by a vendor chart that takes them as values. The first Ansible
   role fetches them on the controller before applying the platform
   ([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
   The node also holds the operator credentials in a Kubernetes Secret.
2. **Synced by the operator.** A unit that needs keys gets an
   `InfisicalSecret` for its folder. A Service syncs only declared keys and rendered
   entries to `<unit>-secrets`. An Application syncs its whole folder by default.
   Private images also get a separate registry pull template.

3. **Read by CI.** An application's pipeline pushes its image with the
   registry's push account, read from `studio-ci` with the job's own OIDC
   token. Warn uses the same identity to read just the Slack webhook.
   Each job requests its own keys by name. Neither needs a repository secret.

## Who holds an identity

| Identity | Held by | Can read |
| --- | --- | --- |
| `studio-host` | `~/.config/studio-infrastructure/.env` on the Mac, this repository's GitHub secrets and the operator's Secret in `secrets-infisical` | all of `studio-infrastructure` and the registry accounts in `studio-ci` |
| `studio-ci` | nobody: federated from GitHub for `main` and version tags | the registry accounts and CI warning webhook |

The founder never hands a secret's value to an agent. During the migration
every move in Infisical was verified by comparing hashes, never by reading a
value.

## The one secret that cannot be regenerated

Every backup is encrypted to a public key committed in this repository. The
private half, `BACKUP_AGE_IDENTITY`, lives in Infisical `/host` and nowhere
on the node ([ADR-024](../decisions/024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md)).
A compromised operator could use `studio-host` to read that key directly.
Admission limits the folders applications can request, but the free plan
offers no path-scoped roles and both project slots are in use. The founder
[accepts that risk](security.md#what-the-gates-do-not-cover) for now
([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)).
Moving the key out of Infisical as part of [offsite recovery](../guides/back-up-and-restore.md#what-exists)
would protect past backups even if the operator credentials leaked.

## What was rejected

- **Secrets in git, encrypted** (sealed secrets, SOPS). Rotation becomes a
  commit, and the history keeps every former value forever.
- **A path written in the manifest.** It is the mistake the derived folder
  removes.
- **One Infisical project per capability or per unit.** More identities to
  manage for one human, with no reader that needs the split. One project,
  folders, and admission on the folder.
- **Merging `studio-ci` into the main project.** It would put the push
  account in a folder the registry itself reads.

## What can go wrong

- **A key is missing in Infisical.** The deploy stops at its first role for a
  bootstrap key. A missing workload key can stop a pod even when its folder syncs.
  When folder sync itself fails, the `InfisicalSecret` stays unsynced and
  the rule `infisical-secret-not-synced` fires after thirty minutes.
- **A folder is missing in one environment.** This happened to a staging
  folder on 13 December 2026: the application's staging release could not
  sync until the founder restored it.
- **A managed Secret is deleted by hand.** The operator does not recreate it
  until its `InfisicalSecret` changes; the gesture is in
  [Rotate a credential](../guides/rotate-a-credential.md).
- **The operator can read more than it needs.** The shared `studio-host`
  identity can read the registry push account alongside the pull account.
  [ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)
  records the conditions for separating those privileges.

## Where it lives

- The derivation of the folder: `src/kubernetes/charts/manifest/templates/_unit.tpl`
  and `secrets.yaml`.
- The bootstrap list: `src/ansible/inventories/group_vars/all/deploy-secrets.yml`.
- The operator: [its README](../../src/kubernetes/services/secrets/infisical/README.md).
- The vendor credentials, their scopes and their names:
  [Outside the repository](outside.md).
- The proof: `specs/specs/secrets/folders/synced.test.ts` on the live cluster,
  `specs/specs/admission/app-deployer-ownership/secrets.test.ts` for the
  refusal.
