# Secrets

No secret is in this repository. Infisical, a hosted vault, holds them in a
tree that mirrors it, and each unit receives its own folder and no other.

> **Protect** · [Security](security.md) · **Secrets** · [Data](data.md)

## Why the folder is derived

A path written by its reader can be wrong, or point at someone else's folder.
So a manifest lists the **keys** it needs and never where they are. The chart
derives the folder from what the unit is, and admission refuses an application
that asks for another
([ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md)).

```text
Project studio-infrastructure
  /host                              the machine and the deploy
  /services/<capability>/<service>   one service
  /applications/<app>                one application, per environment
Project studio-ci
  /                                  what CI reads: registry accounts, the warning webhook
```

`/host` is for a key no single unit owns. A key used only by the deploy still
belongs to its unit's folder if it serves that unit. `studio-ci` is separate
because its reader comes from outside: a job identified by GitHub.

## Three ways a secret travels

```mermaid
flowchart LR
  inf[("Infisical")]
  inf -- "1. synced every 5 minutes" --> op["The operator"] --> sec["Secret in the<br/>unit's namespace"]
  inf -- "2. read once per deploy" --> deploy["Ansible"] --> boot["What must exist before<br/>the operator does"]
  inf -- "3. read with a GitHub identity" --> ci["CI jobs"]
```

1. **To a unit.** The operator copies the unit's keys into its namespace. A pod
   reads them when it starts, so a new value needs a restart.
2. **To the deploy.** A few are needed before the operator runs, or by a tool
   installed ahead of it
   ([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
3. **To CI.** A job proves which repository it is and reads the registry
   accounts. Nothing is stored in the repository.

## Who can read what

| Identity | Used by | Reads |
| --- | --- | --- |
| `studio-host` | the Mac, this repository's deploy, the operator | the whole of `studio-infrastructure`, and the registry accounts |
| `studio-ci` | GitHub jobs on `main` or a version tag. It has no stored secret | `studio-ci` |

The founder alone writes values. An agent never sees one: it checks names,
compares hashes and runs the gestures around them.

## The one that cannot be replaced

Backups are encrypted to a public key kept in this repository. The private
half, `BACKUP_AGE_IDENTITY`, is in `/host` and **exists nowhere else**. Lose
access to that Infisical account and every backup is unreadable. Any other
credential can be issued again.

Two consequences remain open. The operator's identity can read that key, a risk
[accepted for now](security.md#what-the-gates-do-not-cover), and an
independent copy of it is still to be made.

## What was rejected

- **Encrypted secrets in git.** The history keeps every former value.
- **A project per unit.** More identities for one person to manage, and no
  reader that needs the split.

## What can go wrong

| Situation | What happens |
| --- | --- |
| A key is missing | the pod does not start, or the deploy stops at its first step |
| A folder is missing in one environment | nothing syncs there, and an alert fires after 30 minutes |
| A synced Secret is deleted by hand | it does not come back by itself ([the gesture](../guides/rotate-a-credential.md#a-deleted-managed-secret-does-not-come-back)) |

Every key and its reader is in [the secrets reference](../reference/secrets.md).
To replace one: [Rotate a credential](../guides/rotate-a-credential.md).
