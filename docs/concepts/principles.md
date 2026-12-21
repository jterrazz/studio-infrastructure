# Principles

This infrastructure has one goal: **one person can understand it, and agents
can operate it without relying on that person's memory.** Ten rules follow
from that goal and from the situation below. Know them and the rest of the
repository becomes predictable.

> **The whole** · **Principles** · [Architecture](architecture.md)

## The situation

- **One human.** No rotation, no second reviewer. Each notification costs the
  founder's whole attention.
- **Agents do most of the work.** What lives in someone's memory is lost at
  the next session, so a rule has to live in a schema, a policy or a check.
- **One machine.** The products, their telemetry and their alerting run on the
  same Mac and die together.
- **Small public products.** Signews, the portfolio and spwn have real
  visitors, and none needs a second node.
- **Downtime is acceptable, data loss is not.** A few minutes of outage is a
  fair price for a simpler system. A lost row is not.

## The rules

### 1. One machine is the only target

There is one k3s node, in one virtual machine. Its existence is the only
provisioning state. There is no `target` switch: a branch for a second
target is code nobody runs until the day it is wrong
([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).

### 2. Choose downtime over risk to data

A workload that writes to a volume stops before its successor starts, so a file
never has two writers. A missing data directory blocks a pod instead of letting a
database start empty. A move of live data is rehearsed, then done in one
window ([Data](data.md)).

### 3. Every fact has one home

A value written by hand in two files will diverge. Each fact is written once
and everything else derives it. The one deliberate repetition is consent: two
parties sign the same flow, and neither signature can be generated from the
other ([Sharing](sharing.md)).

### 4. One name finds everything

A unit's place in the repository is also its namespace, its secrets folder,
its dashboards folder and its data directory
([Names](names.md)).

### 5. Whoever owns a format owns its file

What we define is written in one strict `manifest.yaml`. What another tool
defines stays in that tool's format: a dashboard is Grafana's JSON, chart
values are the upstream chart's. Nothing is translated
([Units](units.md)).

### 6. A boundary is enforced, then proved

A rule that depends on good behaviour is not a boundary. Each gate has one
place that enforces it and one check that shows it still holds
([Security](security.md)).

### 7. A mechanism names no unit

The helmfile, the charts, the prober and the alert rule for checks contain no
list of services. Adding a unit is adding a folder ([The
boundary](boundary.md)).

### 8. Nothing stays for compatibility

No former format, no alias kept just in case. A transition may exist with a
written end. The estate is small enough to move at once, in a rehearsed
window. Names that differ on purpose are
[listed as exceptions](names.md#the-exceptions).

### 9. A proof sits beside what it proves, and fails loudly

A chart's tests are in the chart, a tool's in its folder. A gate that cannot run
fails; it never passes empty
([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).

### 10. An alert is a request for action

If nobody has anything to do, it is a panel, not a message
([Alerting](alerting.md)).

## How a decision is made

The founder decides. Agents propose, and a second agent, of another model
where possible, challenges the proposal with evidence before anything runs.
Large changes follow one sequence: inventory of the live system, design,
counter-review, rehearsal on a throwaway cluster, one window.

A choice that shapes the tree becomes a [decision record](../decisions/). An
agent writes it `Proposed`; only the founder writes `Accepted`. When it
matters again, the record gives the reason, and the concept page gives the
current state.

## How it got here

| When | What changed | Why |
| --- | --- | --- |
| 2025 | k3s on a rented server, deployed by Argo CD | a first cluster, built like a large one |
| February 2026 | Argo CD removed, CI deploys | an always-on controller to replace one command |
| May 2026 | the server leaves for a virtual machine on the Mac, behind a tunnel | no rent, no public address, data on a disk the founder owns |
| July 2026 | the VictoriaMetrics family; every platform namespace denies by default | fewer moving parts; an audit had found that any pod could delete the metrics |
| October 2026 | applications deploy as their GitHub identity | no cluster credential stored in seven repositories |
| December 2026 | one manifest per unit, one tree of names, consent, Records, alerts redesigned | the same fact lived in up to five files, and they had drifted |

## What was rejected

- **A managed cloud, or several nodes.** They buy availability the products do
  not need with state the founder would have to operate.
- **GitOps (Argo CD, Flux).** With one cluster there is no fleet to
  reconcile. CI runs one command, and a daily check looks for drift.
- **Conventions without a gate.** The record on names had been revised five times,
  each time for one more exception, before a check held them.
