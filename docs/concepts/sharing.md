# Sharing

Some facts are needed by more than one reader: a port, a namespace pattern,
the list of who may read what. Where such a fact is written decides whether
it can drift. Every shared file of this repository belongs to exactly one of
six families, and one ordered question places any new one. This page is that
rule.

> **For:** anyone about to add a file, a table or a constant that two things
> will read. **Before:** [Principles](principles.md), [Units](units.md).
> **Next:** [The boundary](boundary.md), [Develop](../guides/develop.md).

## Why it exists

The repository already held the right idea: every fact has one home
([ADR-016](../decisions/016-every-fact-has-one-home.md)). It lacked a map. A
review in December 2026 found forty facts written in two places by hand,
where the documented list knew seventeen. The namespace prefix alone was
spelled in both charts, the helmfile, the admission policy, Ansible, the
scripts and the application workflows, so changing four values would have
touched about thirty files.

The cause was not carelessness. Policy, contract, generated data and code
sat in the same folders, so nothing told a contributor which kind of file
they were editing, and therefore what a change to it meant
([ADR-043](../decisions/043-sharing.md)).

## The six families

| Family | What it is | Written by | How to recognise it | Examples |
| --- | --- | --- | --- | --- |
| **Policy** | a decision of the platform about someone else: who has a right | the platform, by hand | removing the line removes a right | `src/kubernetes/policy/applications.yaml`, `policy/cluster.yaml`, backup retention |
| **Contract** | a shape two parties must read the same way | its producer, versioned | another repository or chart reads it | the manifest schema, the Record definition, `files/names.yaml`, the chart digests |
| **Declaration** | what a unit says about itself | the unit's owner | lives in the unit's folder | `manifest.yaml`, `telemetry/`, `upstream/`, `versions.yaml` |
| **Mechanism** | code that executes the three above | the platform | it names no unit; a unit's name in it is a defect | chart templates, the helmfile, admission rules, roles, scripts, workflows |
| **Derived** | computed from the others, never edited | a mechanism | sits under `generated/`, has a `--check` in CI | the catalog, the grants projection, the MCP gateway's server list, generated reference pages |
| **Proof** | what shows that one of the others holds | whoever owns what it proves | sits beside its target | each chart's `tests/`, each service's `tests/`, `specs/` for the live platform |

## The placement rule

Ask in order. The first "yes" gives the place.

```mermaid
flowchart TB
  q1{"Can it be computed<br/>from something that exists?"} -- yes --> derived["Derived:<br/>write a generator and its --check"]
  q1 -- no --> q2{"Does it describe one unit?"}
  q2 -- yes --> decl["Declaration:<br/>the unit's folder"]
  q2 -- no --> q3{"Does the platform grant<br/>a right to someone?"}
  q3 -- yes --> policy["Policy:<br/>src/kubernetes/policy/"]

  q3 -- no --> q4{"Must two parties<br/>read it alike?"}
  q4 -- yes --> contract["Contract:<br/>versioned with its producer"]
  q4 -- no --> q5{"Is it code?"}
  q5 -- yes --> mech["Mechanism:<br/>with its responsibility, naming no unit"]
  q5 -- no --> proof["Proof:<br/>beside what it proves"]
```

Two corollaries do most of the work in review:

- **A value written by hand in two files is a defect, unless one of them is
  a consent.** A flow has two signatures, the provider's `to` and the
  consumer's `consumes`. A route has two as well: the platform grants a
  hostname, the application asks for it. Neither can be generated from the
  other, because deriving permission from a request would let a caller grant
  itself access.
- **A mechanism that needs a frozen input ships a generated copy.** The
  owner supplies the generator and a drift check, and the source is changed
  first.

## Follow one fact

A service declares an MCP endpoint on a port. Five readers need it.

```mermaid
flowchart LR
  decl["Declaration<br/>the service's manifest"] -- "make generate" --> cat["Derived<br/>catalog in the chart"]
  cat --> render["A consumer's render,<br/>anywhere, offline"]
  cat -- "make generate" --> gw["Derived<br/>the gateway's server list"]
  pol["Policy<br/>who may call which tool"] --> gwrun["The gateway"]
  gw --> gwrun
  decl -- "deploy" --> rec["Derived<br/>the live Record"]
  rec --> prober["The prober"]
```

The port is written once. The catalog freezes it into a chart version for
offline renders, the Record carries it for what runs now, and the gateway's
server list is generated from the catalog. Who may connect stays a policy,
written by hand, with its own test beside the gateway.

## One channel between repositories

An application's repository needs the schema, the naming grammar, the
catalog and the way a deploy collects its context. All four travel in one
place: the published manifest chart. There used to be five separate
channels, including a digest algorithm copied into another repository. One
versioned package means a change to any shared shape is a chart version,
visible and pinned ([Delivery](delivery.md)).

## The fixed vocabulary

One word, one meaning. The full list is the
[glossary](../reference/glossary.md); these are the pairs most often
confused.

| Word | Means | Not |
| --- | --- | --- |
| node | the machine that runs k3s | "host" |
| host | the level of the tree no service owns | a hostname |
| platform | host plus services: this repository | the applications |
| estate | platform plus applications | |
| capability | the folder above a service | what a consumer asks for |
| contract | what a consumer asks for (`telemetry`, `cli-proxy-api`) | a folder |

## Naming a new file

- Kebab-case and `.yaml`, except what Ansible imposes (`.yml`, snake_case
  roles). Helm keys are camelCase.
- A generated file sits under `generated/` and opens with a
  `generated by <script>` line where the format allows a comment.
- Proofs are named for their subject: `<subject>.test.sh`,
  `<subject>_test.yaml` for a Helm suite, `<subject>.test.ts` for a spec. A
  fixture is named for the shape it exercises, such as
  `web-public-values.yaml`, never for a real application.
- A script has a matching make target. `check-<family>` targets never need a
  cluster; `smoke` and `test` are reserved for the live platform.
- A workflow is one capitalised word, its file the same word in lowercase.
  Dependencies are expressed with `needs`, never by matching a display name.
- A comment states a reason with a keyword: `invariant:`, `hazard:`,
  `value:`, `outside:`. A temporary hazard records its removal condition in
  `TODO.md`.

## What was rejected

- **A central `tests/` folder by language.** Eight of nine shell tests
  proved a service, a role or a chart; each moved beside what it proves. A
  test moves when ownership changes, not when its language does.
- **Publishing the chart from an Ansible role.** Publishing is a
  pipeline step, not node configuration; the role also carried a second copy
  of the digest algorithm.
- **Hand-written reference pages for things a file already states.** They
  are generated, with a check that fails on drift
  ([Develop](../guides/develop.md)).

## What can go wrong

- **A generated file is edited by hand.** `make check` refuses it: every
  generator has a `--check` mode run in CI.
- **A new shared constant is spelled twice "for now".** That is how the
  thirty files happened. The six questions exist to be asked at that moment.
- **Half of a fact lives outside the repository** (a DNS zone setting, a
  tailnet policy). Those few are listed, each with what catches a drift, in
  [External pairs](../reference/external-pairs.md).
