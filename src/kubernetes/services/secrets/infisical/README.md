# Infisical operator

Syncs each unit's own Infisical folder into the one Secret its workloads read,
`<unit>-secrets`, and keeps it in sync.

## Why it is here

Secrets live in Infisical (eu.infisical.com), never in git; the operator is what brings
them into the cluster without the deploy carrying them. The tree of folders and why it
mirrors the repository is
[ADR-036](../../../../../docs/decisions/036-the-infisical-tree-mirrors-the-repository.md);
every secret and its reader is [Secrets](../../../../../docs/reference/secrets.md).

## Boundaries

- It syncs what an `InfisicalSecret` says, and `charts/manifest` renders the only ones:
  one per unit, its derived folder, the keys its workloads list. The ownership policy
  refuses an application any other folder, environment or shape.
- It holds one machine identity for the whole estate, `infisical-credentials` in this
  namespace, written by the deploy from `.env` or CI's secrets.
- Units installed before it (cert-manager) and values an upstream chart takes at install
  (Grafana's admin password) are read by the deploy instead.

## Not in code

- The Infisical project `studio-infrastructure`, its folders and its identity are
  configured in Infisical, by the founder; the tree is
  [Secrets](../../../../../docs/reference/secrets.md).
- A managed Secret deleted by hand does not come back by itself:
  [Operate](../../../../../docs/guides/operate.md#a-deleted-managed-secret-does-not-come-back).
- Its InfisicalSecret schema is vendored for CI
  ([Hand-synced pairs](../../../../../docs/reference/hand-synced-pairs.md)).

## Alerts

For the named object, inspect the operator condition and permissions by name
alone. False, unknown or missing readiness for thirty minutes warns. Compare
object counts with the declared synchronizations. A deleted object or a stale True
can escape the rule. Confirm readiness and the presence of the target key names
without reading values.
