# ADR-043: Sharing by family and the placement rule

**Status:** Accepted
**Date:** 2026-12-16

## Context

[ADR-016](016-every-fact-has-one-home.md) gives each fact one home. A
contributor still has to choose that home. The manifest chart ships both
the catalog and the grants. Changing a service port means regenerating the
catalog. Changing who can read Records requires a platform decision. Both
files look like tables of names. Their location alone cannot tell a reviewer
which change to expect. Similarly, a shell test of a backup belongs with the
role that installs the backup, even when a different tool runs the test.

## Decision

Give each shared artifact one family. Apply the
[placement rule](../concepts/sharing.md) in order. Derive what we can,
keep a unit's Declaration with its owner, put consent in Policy and version
a Contract with its producer. A Mechanism implements those decisions.
A Proof follows the thing it exercises.

The published manifest chart carries the contract across repositories:
the schema, the naming rules (`files/names.yaml`) and the code that collects
deployment context (`deployer/context.sh`). A change to either costs a chart
version. Host is a unit kind with its own namespace, alongside Service and
Application in the schema. The service catalog is a list of Records
(`files/generated/catalog.yaml`). From those Records `make generate` writes
the gateway's MCP server list, while admission stays a separate policy
decision. What the platform grants an application is one table,
`src/kubernetes/policy/applications.yaml`.

The same rule applies to automation. One workflow, `main.yaml`, expresses the
dependencies between checks, images, deployment, publication and verification
for a single commit. It calls the same make targets as a contributor.

## Consequences

- A reader that needs a frozen input can ship a generated copy. Its owner
  must supply a drift check and change the source first.
- Independent consent survives generation. Deriving permission from a
  request would let a caller grant itself access.
- Moving a test follows a change of ownership. A change of language alone
  leaves the test in place.
- The [application boundary](042-the-platform-knows-an-application-only-by-its-grants-and-records.md)
  still applies. A platform test can exercise a contract without importing
  a consumer's manifest.

## Revisions

Revised 2026-12-16: what the record announced is in the tree (chart 3.0.0): the grammar and the context collector ship in the chart, `Host` is a kind, the catalog is a list of Records, the gateway's servers are generated, and `main.yaml` is the one pipeline.
