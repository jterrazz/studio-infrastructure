# Principles

**One person can understand it, and an agent can operate it without asking that person to
remember.** Everything here serves that goal. Know the situation and the ten rules, and you can
guess most of the repository.

## The situation

- **One human.** Nobody else is on call. Each notification costs their whole attention.
- **Agents do most of the work.** What stays in somebody's memory is lost at the next session. So
  a rule lives in a file or in a check.
- **Small public products.** They have real visitors, and none needs a second machine.
- **Downtime is acceptable, data loss is not.** A few minutes of outage buy a simpler system. A
  lost row buys nothing.

## Why one Mac

The studio needs one Linux machine and a stable disk. A rented server did that job until May 2026,
with a monthly rent and a public address to defend. A Mac mini the founder already owned does it
too.

The price is clear: when the Mac stops, everything stops. More machines would bring availability
that these products do not need, and more state for one person to look after.

## Why Kubernetes on a single machine

It is usually sold for large fleets. No record here says why it was first picked over something
lighter. What the repository does show is what it is used for today:

- **Closed by default.** Network rules let two programs talk only if both name each other
  ([ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md)).
- **A guard on every write.** Admission is the step where the cluster accepts or refuses an
  object. It stops an application from touching what belongs to another
  ([ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)).
- **Applications that deploy themselves.** Seven repositories ship on their own, and none stores a
  key to the cluster
  ([ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).
- **A machine rebuilt from files.** Everything the cluster runs is described in git, so it can be
  [deleted and rebuilt](../guides/repave-the-cluster.md).

What it does not bring is a spare: with one node, nothing takes over. So the parts made for many
machines are left out. Its state is one SQLite file, not a replicated store
([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)).

## The ten rules

### 1. One machine is the only target

The code supports one kind of machine. A second would go untested until the day it was needed
([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).

### 2. Choose downtime over risk to data

A program that writes to a disk stops before its new version starts, so a file never has two
writers. If its folder is missing, it refuses to start, because a database that starts empty looks
healthy ([Data](data.md)).

### 3. Every fact has one home

A value written by hand in two files ends up with two values. A review in December 2026 found forty.
Write it once and derive the rest. One repetition is wanted: for a connection, both sides name each
other, so that neither can open it alone
([where a fact goes](../guides/develop.md#where-a-fact-goes)).

### 4. One name finds everything

Know that Grafana is `telemetry/grafana`, and you know where to find its files, its namespace, its
secrets and its dashboards ([names](../../src/kubernetes/README.md#one-name-finds-everything)).

### 5. Whoever owns a format owns its file

A Grafana dashboard stays a Grafana file, beside the manifest. We never invent our own version of it,
so Grafana's documentation still applies.

### 6. A boundary is enforced, then proved

A rule that relies on good behaviour is not a boundary. Each one has a place that enforces it, and a
test that shows it still holds ([Security](security.md)).

### 7. The machinery knows no names

The deploy, the charts and the prober hold no list of services. They read the folders and the
Records. A new tool is mostly a new folder
([what it still needs elsewhere](../../src/kubernetes/services/README.md#add-a-service)).

### 8. Nothing stays for compatibility

No old format, no alias kept just in case. The estate is small enough to move in one go, after a
rehearsal. The few odd names that remain are
[listed with their reason](../../src/kubernetes/README.md#the-exceptions).

### 9. A test that cannot run fails

A green light that checked nothing is worse than a red one. Each test also sits beside what it
proves, so the two change together
([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).

### 10. An alert asks for something

If there is nothing to do, it is a graph and not a message. A channel that cries for nothing is a
channel nobody reads ([Alerts](../../src/kubernetes/services/telemetry/README.md#alerts)).

## How it got here

- **August 2025.** A rented server runs k3s, deployed by Argo CD. A first cluster, built like a
  large one.
- **February 2026.** Argo CD goes, and CI deploys. A permanent controller was replacing one command.
- **May 2026.** The rented server goes. The cluster moves to a virtual machine on the Mac, behind a
  tunnel.
- **July 2026.** Metrics, logs and traces move to one family of tools. Every platform namespace is
  closed by default.
- **October 2026.** Applications deploy with their GitHub identity. No stored key is left.
- **December 2026.** One manifest per unit. The same fact had lived in up to five files, and they no
  longer agreed.

## What was rejected

- **A managed cloud, or several nodes.** More to operate, for availability nobody here needs.
- **A tool that keeps the cluster in line with git, such as Argo CD or Flux.** With one cluster, one
  command does it, and a daily check looks for drift.
- **Naming conventions without a check.** The record on names was revised five times, each time for
  one more exception, before a check held it.

## Next

- [Stories](stories.md): where several of these rules come from.
- [Security](security.md) and [Data](data.md): the two subjects where they matter most.
