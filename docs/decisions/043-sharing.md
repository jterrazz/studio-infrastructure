# ADR-043: Sharing by family and the placement rule

**Status:** Proposed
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

The published manifest chart carries the contract across repositories.
It will carry the naming rules and the code that collects deployment
context. A change to either costs a chart version. Host becomes a unit
kind with its own namespace, alongside Service and Application in the
schema. The service catalog will use the Record shape. From those Records
we can generate the gateway's MCP server list while keeping admission a
separate policy decision.

The same rule applies to automation. One main workflow will express the
dependencies between checks, images, deployment, publication and verification
for a single commit. It will call the same checks as a contributor.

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
