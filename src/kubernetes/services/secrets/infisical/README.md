# Infisical operator

Syncs each unit's own Infisical folder into the one Secret its workloads read,
`<unit>-secrets`, and keeps it in sync. It is for whoever asks how a password reaches a
pod when no secret is in git, in a values file or in a deploy command. It answers
nowhere; the service it reads is Infisical's cloud, `eu.infisical.com`.

## Why it is here

Secrets live in Infisical, never in git. Something has to bring them into the cluster
without the deploy carrying them, so that an application's CI can deploy without ever
seeing a secret value. The operator is that piece: a unit declares the key names it
reads, the chart renders one `InfisicalSecret`, and the operator writes the Secret. Why
the tree of folders mirrors the repository is
[ADR-036](../../../../../docs/decisions/036-the-infisical-tree-mirrors-the-repository.md);
every secret and its reader is [Secrets](../../../../../docs/reference/secrets.md).

## How it works

```mermaid
flowchart LR
  MF["manifest.yaml<br/>secrets: KEY names"] --> CH["manifest chart"]
  CH --> IS["InfisicalSecret<br/>derived folder, derived environment"]
  IS --> OP["operator<br/>secrets-infisical"]
  OP -->|"reads, every 5 min"| INF["Infisical<br/>/services/cap/svc or /applications/app"]

  OP --> SEC["Secret unit-secrets"]
  SEC --> POD["workload env or file"]
  OP --> PULL["Secret registry-credentials<br/>from project studio-ci"]
```

- The folder is derived, never written: `/services/<capability>/<service>` for a Service,
  `/applications/<app>` for an Application, in the environment of the release.
- A unit that pulls from our registry gets a second `InfisicalSecret`, which builds the
  pull secret `registry-credentials` from the separate project `studio-ci`.
- The operator authenticates with `studio-host` through the Secret `infisical-credentials`
  in `secrets-infisical`, written by the deploy's `bootstrap` role.

## Boundaries

- It syncs what an `InfisicalSecret` says, and the manifest chart renders the only ones.
  The admission policy refuses an application any other folder, environment or shape, so
  one application cannot read another's folder by writing its own object.
- Units installed before it (cert-manager) and values an upstream chart takes at install
  (Grafana's admin password) are read by the deploy instead, once, by Ansible
  ([ADR-015](../../../../../docs/decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
- It never writes to Infisical. The founder is the only writer of values.

## What was rejected

- **Secrets in the deploy command or in sealed files in git**: every deployer would hold
  every value, and a rotation would be a commit.
- **Merging `studio-ci` into the main project**: a separate project is the cleanest
  boundary for the identity GitHub federates into, and registry push keys in a folder the
  registry reads would break the mirror rule.
- **A separate operator identity** would still read `/host` on the free plan.
  The project slots are full and roles cannot restrict access by folder.
- **The chart's default object names**: the upstream chart cuts names at 15 characters,
  which rendered `infisical-secre-*`. `fullnameOverride: infisical` keeps them readable.

## What can go wrong

- **A managed Secret deleted by hand does not come back by itself.** The operator
  re-creates it only when the upstream content changes or the object is touched
  ([Rotate a credential](../../../../../docs/guides/rotate-a-credential.md)).
- **A missing folder fails quietly.** The staging folder of signews-api returned 404 from
  2026-12-13 to 2026-12-15 and only the daily Watch saw it. The rule below exists for
  that.
- **Recovery depends on Infisical.** It holds the only documented copy
  of the backup decryption key. Without that account,
  [recovery](../../../../../docs/guides/back-up-and-restore.md#what-exists)
  can fail even with a verified encrypted export.
- **The operator shares `studio-host` with the deploy.** It can read `/host` and
  the registry push account beside the pull pair it needs. The founder
  [accepts this risk](../../../../../docs/concepts/security.md#what-the-gates-do-not-cover).

## Not in code

- The Infisical project `studio-infrastructure`, its folders, its environments (`prod`,
  `staging`) and its identities are configured in Infisical, by the founder
  ([Outside the repository](../../../../../docs/reference/outside.md#infisical)).
- The operator authenticates as `studio-host`, the deploy's own identity. The Free plan
  has no role scoped to a folder and no spare project, so a second identity would read
  the same tree
  ([ADR-049](../../../../../docs/decisions/049-one-infisical-identity-reads-the-whole-tree.md)).
- The tree was moved to its final shape on 2026-12-15: 13 folders copied, each key
  compared by SHA-256 without reading a value, then the old folders removed.
- Its `InfisicalSecret` schema is vendored for CI
  ([Pairs to keep equal](../../../../../docs/reference/outside.md#pairs-to-keep-equal)).

## Alerts

One rule. The operator has no check of its own: a stopped operator is
`host-deployment-unavailable`, and a workload missing its Secret fails its own check.

### infisical-secret-not-synced

Why: an InfisicalSecret with no True readiness for thirty minutes means a unit runs on stale secrets or will not start after its next restart. The staging folder lost on 2026-12-13 went unseen for two days.

Respond: read the named object's conditions (`kubectl describe infisicalsecret`), then
check that the folder and environment exist in Infisical and that the identity may read
them. Confirm readiness and the presence of the expected key names, never the values. A
deleted object escapes the rule: compare the inventory with **Host > Cluster**, panel 42.
