# Principles

Ten rules explain almost every file of this repository. Each one answers a
constraint of the situation: one founder, one machine, a handful of small
public products, and agents doing most of the work. Read this page once and
the rest of the manual becomes predictable.

> **For:** anyone discovering the estate, and any agent about to propose a
> change. **Before:** the [README](../../README.md). **Next:**
> [Architecture](architecture.md), then the concept your change touches.

## The situation that forces the rules

- **One human.** There is no on-call rotation and no second reviewer. Every
  notification costs the founder's whole attention, and every convention has
  to be checkable by a machine, because nobody else will check it.
- **One machine.** The cluster, its telemetry and its alerting run on the same
  Mac. They die together, so nothing that runs on it can announce its own
  death, and a second target would double the work for no user.
- **Small public products.** Signews, the portfolio and spwn serve real
  visitors, but none needs more than one node. A cloud bill and a control
  plane to babysit would cost more than the outage they prevent.
- **Agents operate.** Most changes are written by coding agents and reviewed
  by the founder. A rule that lives in someone's memory is lost at the next
  session, so rules live in schemas, admission policies and checks.
- **Downtime is acceptable, data loss is not.** A few minutes of outage in a
  planned window is a fair price for a simpler system. A lost row is not.

## The rules

| # | Rule | Decision |
| --- | --- | --- |
| 1 | One machine is the only target | [ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md) |
| 2 | Downtime is acceptable, data loss is not | [ADR-031](../decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md) |
| 3 | Every fact has one home | [ADR-016](../decisions/016-every-fact-has-one-home.md), [ADR-043](../decisions/043-sharing.md) |
| 4 | A name says who owns the thing, and one tree runs everywhere | [ADR-045](../decisions/045-names-and-paths-follow-one-grammar.md) |
| 5 | Whoever owns a format owns its file | [ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md) |
| 6 | A boundary is enforced by construction, then proved | [ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md), [ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md) |
| 7 | A mechanism names no unit | [ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md), [ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md) |
| 8 | Nothing stays for compatibility | this page |
| 9 | A proof lives beside what it proves, and fails loudly | [ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md) |
| 10 | An alert is a request for action | [ADR-044](../decisions/044-only-actionable-service-failures-notify.md) |

### 1. One machine is the only target

The cluster is single-node k3s on one OrbStack VM. There is no provisioning
state: the VM exists or it does not. There is no GitOps controller: a deploy
is `helmfile apply`, run by CI. There is no `target` switch anywhere, because
a branch for a second target is code nobody runs until the day it is wrong.
The machine itself is described in [The node](node.md).

### 2. Downtime is acceptable, data loss is not

This asymmetry decides many small things. A workload that mounts a volume is
replaced with `Recreate`, a short outage, instead of risking two writers. The
monthly snapshot stops the cluster to be consistent. A rename of live data is
rehearsed, then done in one window. The `storage` section of a manifest is the
only place where a typo can lose data, so it is the one place where nothing is
derived silently. See [Data](data.md).

### 3. Every fact has one home

A value written by hand in two files will diverge. So a fact is written once,
and every other reader derives it or receives a generated copy with a drift
check. The six families of [Sharing](sharing.md) say where a new fact belongs.
The only deliberate repetition is consent: two parties each sign the same
flow, and neither signature can be generated from the other.

### 4. A name says who owns the thing

One word finds a service's folder, namespace, secrets, dashboards and data.
The same tree, `services/<capability>/<service>` and `applications/<app>`,
runs through the repository, Kubernetes, Infisical, Grafana and the disk. A
hostname names the contract a client configures, never the software behind
it. The grammar and its few exceptions are in [Names](names.md).

### 5. Whoever owns a format owns its file

What is written in the estate's vocabulary is one strict file per unit,
`manifest.yaml`. What is written in another tool's vocabulary keeps that
tool's file: a Grafana dashboard is Grafana's JSON, a Helm values file is the
upstream chart's. Nothing is translated twice. See [Units](units.md).

### 6. A boundary is enforced by construction, then proved

A rule that depends on good behaviour is not a boundary. A flow needs the
consent of both ends. An application can write only what its own manifest
renders, and the API server refuses the rest. Every namespace denies by
default. Each gate has one place that enforces it and one check that proves
it, listed in [Security](security.md).

### 7. A mechanism names no unit

The helmfile, the charts, the admission policies, the prober and the generic
alert rule contain no list of services and no application name. Adding a unit
is adding a folder. The platform knows an application only through what it
grants it and what the application publishes about itself: see
[The boundary](boundary.md).

### 8. Nothing stays for compatibility

There is no support for a former format and no alias kept "just in case". A
transition is allowed to exist, with a written end: a renamed hostname is
served beside its successor until a counter shows no caller, then removed.
Perfection is asked of the final state, not of the path to it. The names that
stay different on purpose are written down as exceptions in
[Names](names.md#the-exceptions).

### 9. A proof lives beside what it proves

A chart's tests sit in the chart, a service's in its folder, a role's in the
role, and the live platform is proved by one suite run from two vantages. A
gate that cannot run fails instead of passing empty. See
[Test](../guides/test.md).

### 10. An alert is a request for action

A message reaches the founder only when someone outside is affected, or when
something irreversible is hours away, and a precise gesture exists. Everything
else is displayed, not sent. See [Alerting](alerting.md).

## How a decision is made here

The founder decides. Agents propose, and a second agent of another model
challenges the proposal before anything is executed. The pattern that produced
this tree was always the same: an inventory read from the live system, a
design, a counter-review, a rehearsal on a throwaway cluster, then one window.

A decision that shapes the tree becomes a record in
[decisions/](../decisions/). An agent writes it `Proposed`; only the founder
writes `Accepted`. A record states what holds today: when the tree changes it,
the record is revised in place with a dated line, and git keeps the former
wording.

## How it got here

The estate did not start in this shape. Three moves explain what a reader may
still meet in git history:

- **Autumn 2026: from a rented server to one Mac.** The cluster left Hetzner
  for an OrbStack VM, and the telemetry stack moved to the VictoriaMetrics
  family ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md),
  [ADR-005](../decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
- **14 and 15 December 2026: the restructure.** Two charts and several file
  formats became one manifest per unit and one chart. Services were filed by
  capability. Secrets, dashboards and namespaces took the same tree. The
  cutover was rehearsed four times, then run step by step with no row lost.
- **15 and 16 December 2026: names, paths and alerts.** Hostnames took the
  contract's name, volumes moved to one derived root, every datastore was
  upgraded, the two internal consoles merged into studio-os, and the alerts
  were redesigned around action.

What remains open is in [TODO.md](../../TODO.md): the offsite backup, the move
to a station server and the machine renames are the largest.

## What was rejected

- **A managed cloud or a multi-node cluster.** It solves availability the
  products do not need and adds state the founder would have to operate.
- **A GitOps controller.** It would be one more always-on component holding
  credentials, to replace a deploy that is already one command run by CI.
- **Compatibility layers.** Supporting two formats doubles every test. The
  estate is small enough to move everything at once, in a rehearsed window.
- **Conventions without a gate.** A naming rule nobody checks had drifted five
  times before it was encoded in the chart and the admission policy.
