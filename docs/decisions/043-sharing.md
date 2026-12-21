# ADR-043: Sharing by family and the placement rule

**Status:** Accepted
**Date:** 2026-12-16

## Context

[ADR-016](016-every-fact-has-one-home.md) gives each fact one home. A contributor
still has to choose that home, and location alone did not help.

The manifest chart, for example, ships both the catalog and the grants. Both look
like tables of names. But changing a service's port means regenerating the catalog,
while changing who can read Records is a decision of the platform. A reviewer could
not tell which kind of change to expect.

Tests raise the same question. A shell test of a backup belongs with the role that
installs the backup, even when a different tool runs it.

## Decision

Each shared file belongs to one of six families, and the
[placement rule](../guides/develop.md#where-a-fact-goes), applied in order, says which.

- **Derived**: what can be computed is computed.
- **Declaration**: what a unit says about itself stays with its owner.
- **Policy**: consent given to someone else.
- **Contract**: a shape two parties share, versioned with its producer.
- **Mechanism**: the code that implements the others.
- **Proof**: a test, beside the thing it exercises.

### The contract between repositories

The published manifest chart carries it:

- the schema, in which `Host` is a kind with its own namespace, beside `Service` and
  `Application`;
- the naming rules (`files/names.yaml`);
- the code that collects deployment context (`deployer/context.sh`).

A change to any of them costs a chart version. The service catalog is a
list of Records (`files/generated/catalog.yaml`). `make generate` writes the
gateway's MCP server list from it, while admission stays a separate policy decision.
What the platform grants an application is one table,
`src/kubernetes/policy/applications.yaml`.

### One pipeline for one commit

One workflow, `main.yaml`, orders checks, images, deployment, publication and
verification for a single commit. It calls the same make targets as a contributor.

## Consequences

- **A reader that needs a frozen input can ship a generated copy.** Its owner must
  supply a drift check, and change the source first.
- **Independent consent is never generated.** Deriving a permission from a request
  would let a caller grant itself access.
- **A test moves when the owner of its target changes.** A change of language alone
  leaves it in place.
- **The [application boundary](042-the-platform-knows-an-application-only-by-its-grants-and-records.md)
  still applies.** A platform test can exercise a contract without importing a
  consumer's manifest.

## Revisions

Revised 2026-12-16: what the record announced is in the tree (chart 3.0.0): the grammar and the context collector ship in the chart, `Host` is a kind, the catalog is a list of Records, the gateway's servers are generated, and `main.yaml` is the one pipeline.
