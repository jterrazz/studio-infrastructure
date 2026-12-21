# Infisical operator

Brings each unit's secrets from Infisical into the cluster and keeps them up to
date. Thanks to it, a password reaches a pod without passing through git, a values
file or a deploy.

Infisical itself is a cloud service, at `eu.infisical.com`. Only its operator
([upstream](https://infisical.com/docs/integrations/platforms/kubernetes/overview))
runs here, and it serves no page.

## Why it is here

An application's CI must be able to deploy without ever seeing a secret. So a
manifest lists only the names of the keys it reads. The operator fetches the
values, from inside the cluster.

The folders in Infisical follow the tree of the repository
([ADR-036](../../../../../docs/decisions/036-the-infisical-tree-mirrors-the-repository.md)).
Every secret and its reader are listed in
[Secrets](../../../../../docs/concepts/security.md#secrets).

## How it works

```mermaid
flowchart LR
  MF["manifest.yaml<br/>secrets: key names"] --> CH["manifest chart"]
  CH --> IS["InfisicalSecret<br/>folder and environment"]
  IS --> OP["operator"]
  OP -->|"reads, every 5 min"| INF["Infisical"]

  OP --> SEC["Secret &lt;unit&gt;-secrets"]
  SEC --> POD["the unit's pods"]
  OP --> PULL["Secret registry-credentials"]
```

- **The folder is derived, never written.** It is
  `/services/<capability>/<service>` for a Service and `/applications/<app>` for an
  Application, in the environment of the release.
- **A unit that pulls from our registry gets a second Secret**,
  `registry-credentials`. Its values come from a separate Infisical project,
  `studio-ci`.
- **The operator signs in as `studio-host`.** The deploy's `platform_bootstrap` role
  writes that login as the Secret `infisical-credentials`, in `secrets-infisical`.

## Boundaries

- **One application cannot read another's folder.** The chart renders the only
  `InfisicalSecret` objects. Admission refuses an application any other folder,
  environment or shape.
- **It cannot serve what is installed before it.** cert-manager's token is read by
  the deploy instead
  ([ADR-015](../../../../../docs/decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
- **It never writes to Infisical.** The founder alone sets the values.

## What was rejected

- **Secrets in the deploy command, or encrypted in git.** Every deployer would hold
  every value, and each rotation would be a commit.
- **Merging `studio-ci` into the main project.** GitHub signs in to that project. A
  separate one is the cleanest limit to what it can read.
- **An identity for the operator alone.** On the free plan, a role cannot be limited
  to a folder and no project is left. It would read the same tree
  ([ADR-049](../../../../../docs/decisions/049-one-infisical-identity-reads-the-whole-tree.md)).
- **The chart's default names.** They are cut at 15 characters, which gave
  `infisical-secre-*`. `fullnameOverride: infisical` keeps them readable.

## What can go wrong

- **A Secret deleted by hand does not come back.** The operator recreates it only
  when its content changes in Infisical or when its object is touched
  ([how to bring it back](../../../../../docs/guides/rotate-a-credential.md#a-deleted-managed-secret-does-not-come-back)).
- **A missing folder makes no noise.** The staging folder of signews-api was gone
  from 13 to 15 December 2026, and only the daily tests saw it. The rule below
  exists for that.
- **Recovery depends on Infisical.** It holds the only documented copy of the key
  that decrypts the backups. Without that account,
  [recovery](../../../../../docs/guides/back-up-and-restore.md#what-exists) can fail
  even with a good export.
- **It can read more than it needs.** Its identity is the deploy's. It can open
  `/host` and the registry's push account. The founder
  [accepts this risk](../../../../../docs/concepts/security.md#what-the-gates-do-not-cover).

## Not in code

- **The project, its folders, its environments and its identities** are set in
  Infisical by the founder
  ([Outside the repository](../../../../../docs/reference/outside.md#infisical)).
- **The `InfisicalSecret` schema** is copied into this repository for CI
  ([Pairs to keep equal](../../../../../docs/reference/outside.md#pairs-to-keep-equal)).
- **The tree took its present shape on 15 December 2026.** Thirteen folders were
  copied and each key compared by its hash, without reading a value. The old
  folders were then removed.

## Alerts

There is one rule. A stopped operator raises `host-deployment-unavailable`, and a
pod without its Secret fails its own unit's check.

### infisical-secret-not-synced

Why: a unit's secrets have not synced for thirty minutes. It runs on old values, and may not start after its next restart. A staging folder lost on 13 December 2026 went unseen for two days.

Respond: run `kubectl describe infisicalsecret` on the object named and read its
conditions. Then check in Infisical that the folder and the environment exist, and
that the identity may read them. Recovered when the object is ready and the Secret
holds the expected key names. Never print the values.

A deleted object escapes this rule. Compare the list with panel 42 of
**Host > Cluster**.
