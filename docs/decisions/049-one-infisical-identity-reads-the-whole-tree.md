# ADR-049: One Infisical identity reads the whole tree, an accepted risk

**Status:** Accepted
**Date:** 2026-12-18

## Context

The deploy and the in-cluster operator authenticate to Infisical as one
identity. The operator needs the folders of services and applications. The
identity also reads `/host`, where the backups' private key sits
([ADR-024](024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md)),
and the registry's push account.

A second identity for the operator was written. On the Free
plan it changes nothing: a role cannot be scoped to a folder, so the second
identity would read `/host` too, and both project slots are taken, so the
host's secrets cannot move to a project of their own.

## Decision

- **One identity, `studio-host`**, for the deploy and the operator. The name
  says the widest thing it reads.
- **The risk is accepted**: an attacker who takes over the operator's pod
  reads every secret, the backup key included.
- **It is narrowed by what surrounds it.** The operator runs alone in its
  namespace under the restricted pod security level, and mounts its credentials
  from a Secret in that namespace. Applications cannot ask for another
  unit's folder ([ADR-036](036-the-infisical-tree-mirrors-the-repository.md)).
- **`studio-ci` stays a separate project and identity**, federated from
  GitHub, without a stored client secret.

## Consequences

- Three places hold the same client id and secret: the Mac's
  `~/.config/studio-infrastructure/.env`, this repository's Actions secrets
  and the operator's Secret.
- The split returns with either of two changes: a paid plan with roles
  scoped by path, or a free project slot. Recheck the assumptions in
  [pull request 38](https://github.com/jterrazz/studio-infrastructure/pull/38)
  before applying the split.
- Moving the backup key out of Infisical, with the offsite work, removes
  most of the risk whatever the plan.

## Revisions

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the founder's decision of that day, which closed
[pull request 38](https://github.com/jterrazz/studio-infrastructure/pull/38).
