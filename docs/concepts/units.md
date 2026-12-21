# Units

A unit is the only thing the estate deploys: one folder, one `manifest.yaml`,
one identity. A vendor's database tool and the founder's own API are described
by the same file and rendered by the same chart.

> **Run** · [The node](node.md) · **Units** · [Names](names.md)

## Why one file

Before December 2026 a service was described in up to five places: chart values,
a service file, a helmfile entry, a network policy, a list in the prober. Adding
a tool meant touching all five, and they drifted. One file under one strict
schema can be reviewed in one diff, and everything else can be derived from it
([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## Three kinds

| Kind | What it is |
| --- | --- |
| `Service` | a third-party tool. Its folder is in this repository |
| `Application` | the founder's code, one release per environment. Its folder is `.infrastructure/` in its own repository |
| `Host` | the machine, the cluster and the ingress seen as one. It runs nothing; it carries their dashboards and alert rules |

## The folder

```text
<unit>/
  manifest.yaml            ours: what the unit is
  telemetry/dashboards/    Grafana's format, one file per audience
  telemetry/alerts/        Grafana's format, one file per rule group
  upstream/                the tool's own format: chart values, config files
  image/                   a build context, when the tool ships no image
  tests/                   proofs of this unit
  README.md                what the code cannot say
```

**Whoever owns a format owns its file.** What we define is in the manifest.
What another tool reads keeps that tool's format, in a folder named after it.

## The manifest

Each section answers one question. The chart derives the rest.

| Section | You say | You get |
| --- | --- | --- |
| `identity` | what this is | labels, titles, the unit's entry in Studio OS |
| `runtime` | what runs: image, memory, secret names | Deployments or CronJobs, Services, a synced Secret |
| `storage` | which data must survive | a volume that is never deleted with its release |
| `connections` | who may reach it, what it uses | routes, DNS, certificates, network policies, injected addresses |
| `health` | what healthy means | probes, and the checks the prober runs |
| `environments` | what differs per environment (applications) | one release per environment |

The sections live in one file because they refer to each other: a check names a
connection, which names a workload. One schema judges them together, and an
unknown key fails the render instead of being ignored.

One value is never derived: **the directory of a volume**. A derived path that
differed from where the data really is would start a database empty beside its
data.

Every key is in [the manifest reference](../reference/manifest.md).

## Three ways to run

Tools arrive in three shapes, and `runtime` accepts each.

- **Workloads.** Each key is a Deployment, or a CronJob if it has a
  `schedule`. This is the only shape an application uses, and its CI injects
  the image it just built.
- **An upstream chart** (`runtime.chart`). The vendor's chart is installed
  as-is. A second release beside it, `<service>-manifest`, adds what the
  vendor does not know: volumes, secrets, routes, policies, the Record.
- **Bundled** (`runtime.bundled`). Something k3s already runs, which is
  Traefik. Only the companion release is installed.

## From folders to releases

Nothing lists the units. The helmfile reads the folders and installs what it
finds, in an order where each release finds what it needs
([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)).

```mermaid
flowchart LR
  tree["The folders"] --> p1["1. Cluster<br/>namespaces, permissions, admission"]
  p1 --> p2["2. Operators<br/>charts that define new resource types"]
  p2 --> p3["3. Claims<br/>volumes and Secrets"]
  p3 --> p4["4. Everything else"]
```

An application takes the other road: its own pipeline renders its manifest
with the published chart and installs the result ([Delivery](delivery.md)).

## The Record

For each unit the chart also writes a **Record**: a small custom resource that
states what the unit is, exposes, consumes and checks, with every address
resolved. The prober and Studio OS list the Records and read nothing else
about a unit. That is why a unit added today is checked and displayed today,
with no change anywhere else ([Records](../reference/records.md)).

## What was rejected

- **Two charts**, one for applications and one for services. They described
  the same things twice and drifted.
- **Our own format for dashboards and rules.** Grafana's is large and moves; a
  translation layer would be a second product. The chart derives only their
  identity: folder, uid, title.
- **Asking the live cluster** what a consumed service looks like (Helm's
  `lookup`). Tests, `make diff` and an application's CI cannot see it. A
  [generated catalog](connections.md#the-catalog) serves them all.

## What can go wrong

- **A mistyped workload name in an environment** adds a second workload, since
  sections merge by key. Read the rendered names before shipping.
- **A renamed unit loses its volume.** The release name and namespace are the
  identity of the data. A rename is an operation, not an edit.
- **An application sees a service change late**: at the chart version it pins.

## Where it lives

The schema is `src/kubernetes/charts/manifest/values.schema.json`.
[The chart's README](../../src/kubernetes/charts/manifest/README.md) describes
what each section renders. To write a unit:
[Add a service](../guides/add-a-service.md) or
[Add an application](../guides/add-an-application.md).
