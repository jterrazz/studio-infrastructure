# Units

A unit is the one thing the estate deploys: one folder, one `manifest.yaml`,
one identity. A database tool from a vendor and the founder's own
API are described by the same file and rendered by the same chart. This page
explains that contract and why it has this shape.

> **For:** someone about to read or write a manifest. **Before:**
> [Architecture](architecture.md). **Next:**
> [the manifest reference](../reference/manifest.md) for every key, then
> [Add a service](../guides/add-a-service.md) or
> [Add an application](../guides/add-an-application.md).

## Why it exists

Before December 2026 a service was described in up to five places: a values
file for one of two charts, a `service.yaml`, a helmfile entry, a network
policy and a list in the prober. Adding a tool meant touching all five, and
the five drifted. One file under one strict schema makes a unit reviewable in
one diff, and lets everything else be derived from it
([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## Three kinds

| Kind | What it is | Namespace | Secrets folder | Grafana folder |
| --- | --- | --- | --- | --- |
| `Host` | the node, the cluster and the ingress seen as one; runs nothing | `host` | `/host` | `Host` |
| `Service` | a third-party tool | `<capability>-<service>` | `/services/<capability>/<service>` | `Services/<capability>/<service>` |
| `Application` | the founder's code, one release per environment | `<app>-<environment>` | `/applications/<app>` | `Applications/<app>` |

A unit never writes any of these. The chart derives them from the unit's kind,
its place in the tree and one grammar file ([Names](names.md)).

## The folder

**Whoever owns a format owns its file.** What is written in the estate's
vocabulary is the manifest. What another tool reads keeps that tool's format,
in a folder named for its owner.

```text
<unit>/                    services/<capability>/<service>/, or an app's .infrastructure/
  manifest.yaml            ours: identity, runtime, storage, connections, health
  telemetry/dashboards/    Grafana's: one <audience>.json per dashboard
  telemetry/alerts/        Grafana's: one <group>.yaml per rule group
  upstream/                the tool's own: chart values, config files
  image/                   a build context, when the tool ships no image
  tests/                   proofs of this unit
  README.md                what the code cannot say
```

## The manifest, section by section

Each section answers one question, and a change usually touches one.

| Section | Question it answers | What the chart derives from it |
| --- | --- | --- |
| `identity` | what is this, in one sentence | labels, the Record, dashboard identifiers |
| `runtime` | what runs, with which image, memory and secrets | Deployments or CronJobs, Services, the synced Secret |
| `storage` | what data must survive | a `Retain` hostPath volume and its claim |
| `connections` | who may reach it, what it reaches | routes, certificates, DNS, network policies, injected env |
| `health` | what does healthy mean | kubelet probes, the checks the prober runs |
| `environments` | what differs per environment (applications) | one release per environment |

One file, because the sections reference each other: a check names a
connection, which names a workload. One schema judges them together, and an
unknown key fails the render instead of being ignored.

```mermaid
flowchart LR
  subgraph manifest["manifest.yaml"]
    runtime
    storage
    connections
    health
  end

  runtime --> deploy["Deployment, Service"]
  runtime --> secret["InfisicalSecret"]
  storage --> pv["PersistentVolume, claim"]
  connections --> route["IngressRoute, DNS, certificate"]
  connections --> policy["NetworkPolicy halves"]
  health --> probes["Probes"]
  health --> record["Record"]
  connections --> record
```

## Three ways to run

`runtime` takes one of three shapes, because third-party tools arrive in three
shapes.

- **Workloads.** Each key is a Deployment, or a CronJob when it has a
  `schedule`. The tool's image is pinned in the manifest; an application's CI
  injects the image it just built.
- **An upstream chart.** `runtime.chart` names a vendor's Helm chart and its
  values file under `upstream/`. The helmfile installs two releases: the
  vendor's chart, and beside it the manifest chart rendering what the vendor
  does not know (volumes, the Secret, routes, policies, the Record).
- **Bundled.** `runtime.bundled` describes something k3s itself runs, which
  is Traefik. The helmfile installs the companion release alone.
  The unit still declares its connections and health like any other.

## From the tree to releases

Nothing lists the units. The helmfile reads the directory tree and produces
releases from folders that hold a manifest, in four passes so that each
release finds what it needs
([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)).

```mermaid
flowchart LR
  tree["services/*/*/manifest.yaml<br/>host/manifest.yaml"] --> helmfile
  helmfile --> p1["1. cluster<br/>namespaces, RBAC, admission, CRD"]
  p1 --> p2["2. operators<br/>charts that install CRDs"]
  p2 --> p3["3. claims<br/>volumes and Secrets upstream charts mount"]
  p3 --> p4["4. everything else"]
```

A unit is named after its folder, and the helmfile fails when a manifest's
`identity.name` disagrees. A release's name and namespace are the identity of
its data: renaming either orphans the volume it bound, which is why a rename
is an operation of its own ([Data](data.md)).

An application takes the other road: its own CI pulls the published chart at
a pinned version and digest, renders its manifest, and installs the result as
its GitHub identity ([Delivery](delivery.md)).

## The Record

The chart writes one **Record** per manifest release: a small custom resource stating
what the unit is, exposes, consumes and checks, with every name resolved. It
is the only thing the prober and studio-os read, and they may only list it.
So a unit added yesterday is probed and displayed today with no change
anywhere else ([Health](health.md), [Records](../reference/records.md)).

The same shape is frozen into the chart as the **catalog**: the Records of
every service, generated from the tree. It is what `consumes` resolves
against when a manifest is rendered far from the cluster
([Connections](connections.md#the-catalog)).

## What was rejected

- **Deriving the volume's directory silently.** Every other name is derived,
  but `storage.<volume>.path` is always written: a derived path that differed
  from where the data really is would start a database on an empty directory.
- **A Helm `lookup` against the live cluster** to resolve a consumed service.
  It is invisible to `helm template`, to the unit tests and to an
  application's CI. A generated file in the chart is seen by all of them.
- **Translating dashboards and alerts into our vocabulary.** Grafana's formats
  are large and change; a translation layer would be a second product. The
  chart derives only their identity: uid, title, folder
  ([ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
- **Keeping two charts**, one per kind
  ([ADR-010](../decisions/010-every-workload-renders-through-two-charts.md)).

## What can go wrong

- **A change to a service reaches applications late.** The catalog travels in
  the published chart, so an application sees a new port or consumer only at
  the chart version it pins.
- **A typo in an environment.** Maps merge by key. A misspelt workload
  name can add a second workload. Read the rendered list before shipping.
- **Changing a volume's type or path.** Kubernetes refuses to change a
  volume's source. The object is deleted and created again, the directory
  untouched; it is never patched.

## Where it lives

- The schema: `src/kubernetes/charts/manifest/values.schema.json`.
- What the chart renders, behaviour by behaviour:
  [the chart's README](../../src/kubernetes/charts/manifest/README.md).
- The derivation of releases: `src/kubernetes/helmfile.yaml.gotmpl`, proved by
  `src/kubernetes/tests/helmfile-passes.test.sh`.
- The synthetic manifests the chart is proved on:
  `src/kubernetes/charts/manifest/ci/`.
