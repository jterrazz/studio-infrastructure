# Sharing

Some facts have several readers: a port, a naming pattern, a list of rights.
Where such a fact is written decides whether it can drift. Every shared file
belongs to one of six families, and one ordered question places a new one.

> **Change** · [Delivery](delivery.md) · [The boundary](boundary.md) ·
> **Sharing** · next: [Telemetry](telemetry.md)

## Why families

A review in December 2026 found forty facts written by hand in two places. The
cause was not carelessness. Rights, contracts, generated data and code sat in
the same folders, so nothing told a contributor which kind of file they were
editing, and what a change to it meant
([ADR-043](../decisions/043-sharing.md)).

## The six families

| Family | What it is | How to recognise it | Example |
| --- | --- | --- | --- |
| **Policy** | the platform decides about someone else | a line gives a right | `src/kubernetes/policy/` |
| **Contract** | a shape two parties must read alike | another repository or chart reads it; it has a version | the manifest schema, `names.yaml` |
| **Declaration** | a unit speaks about itself | it is in the unit's folder | `manifest.yaml`, `telemetry/` |
| **Mechanism** | code that executes the others | it names no unit | templates, the helmfile, roles, scripts |
| **Derived** | computed, never edited | it is under `generated/` and CI refuses a stale one | the catalog |
| **Proof** | shows that one of the others holds | it sits beside its target | `tests/`, `specs/` |

## Where a new fact goes

Take the first yes.

```mermaid
flowchart TB
  q1{"Can it be computed<br/>from something that exists?"} -- yes --> derived["Derived:<br/>write a generator"]
  q1 -- no --> q2{"Does it describe one unit?"}
  q2 -- yes --> decl["Declaration:<br/>the unit's folder"]
  q2 -- no --> q3{"Does it give someone a right?"}
  q3 -- yes --> policy["Policy"]
  q3 -- no --> q4{"Must two parties<br/>read it alike?"}

  q4 -- yes --> contract["Contract:<br/>versioned with its producer"]
  q4 -- no --> q5{"Is it code?"}
  q5 -- yes --> mech["Mechanism"]
  q5 -- no --> proof["Proof:<br/>beside what it proves"]
```

**A value written by hand in two files is a defect, unless one is a consent.**
A provider's `to` and a consumer's `consumes` look like a repetition. They are
two signatures. Deriving a permission from a request would let the caller
admit itself.

## One fact, followed

A tool declares, once, that it serves MCP on a port. Nobody types that port
again.

```mermaid
flowchart LR
  decl["Declaration<br/>the tool's manifest"] --> cat["Derived<br/>the catalog, in the chart"]
  cat --> render["Any manifest that uses it"]
  cat --> gw["Derived<br/>the gateway's server list"]
  decl -- "deploy" --> rec["Derived<br/>its live Record"] --> prober["The prober"]
  pol["Policy<br/>who may call which tool"] --> gate["The gateway"]
  gw --> gate
```

## Between repositories

Everything an application needs from the platform travels in one versioned
package, the published chart. There used to be five channels, one of them an
algorithm copied into another repository. A change to any shared shape is now
a visible version, adopted when each side is ready.

A few facts have their other half outside any repository, in a vendor's
console. They are listed, each with what catches a drift, in
[Outside the repository](../reference/outside.md#pairs-to-keep-equal).

## What was rejected

- **One folder for all tests.** A test moves with the thing it proves, not
  with its language.
- **Reference pages copied from files.** They go stale. `make generate VIEW=…`
  prints them from the source.

The habits that follow, file names and comments included, are in
[Develop](../guides/develop.md).
