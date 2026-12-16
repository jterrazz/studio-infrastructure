# The boundary

The platform and the applications are separate things with one narrow
contact surface. The platform knows an application only by what it grants it
and by what the application publishes about itself. It never holds a copy of
an application's manifest, and no test, fixture or script here is keyed on a
real application. This page explains that line and why crossing it is a
defect.

> **For:** anyone tempted to add an application's name to this repository,
> and anyone starting a new application. **Before:** [Units](units.md),
> [Sharing](sharing.md). **Next:**
> [the deploy contract](../reference/deploy-contract.md),
> [Policy](../reference/policy.md),
> [Add an application](../guides/add-an-application.md).

## Why it exists

During the restructure the chart's test folder accumulated copies of every
application's manifest, "to make sure the chart still renders them". Within
a day the copies were stale, tests were named after applications, and a
change in an application's repository could turn this repository red. The
founder called it what it was: a boundary fault. Applications had leaked
into the infrastructure.

A copy has two owners and therefore none. The rule that replaced it is
short ([ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

## The rule

```mermaid
flowchart LR
  subgraph platform["This repository"]
    policy["Policy<br/>policy/applications.yaml"]
    chart["The published chart"]
  end

  subgraph app["An application's repository"]
    manifest[".infrastructure/manifest.yaml"]
    ci["Its own CI"]
  end

  subgraph cluster["The cluster"]
    adm["Admission"]
    record["The application's Record"]
  end

  policy -- "grants: hosts, rights" --> adm
  chart -- "pinned version" --> ci
  manifest --> ci
  ci -- "deploys as itself" --> adm
  adm --> record
  record -- "listed, live" --> readers["prober, studio-os"]
```

**Downward, the platform gives two things.** A chart, published and
versioned, that any application renders itself against. And grants, written
in one policy file: the hostnames an application may route, the rights it
holds (reading Records, probing units), and a repository pairing when an
application is not named after its repository.

**Upward, the application gives one thing.** Its Record, written by the
chart at deploy time, live in the cluster. Studio OS reads Records and metrics. Route tests also read smoke
annotations on the IngressRoutes. Nothing else crosses. An application's manifest, tests, dashboards and
rules stay in its repository, and its own CI validates the manifest against
the chart version it pins before anything builds.

## Where an application's name may appear here

Only where the name is the platform's own decision, and in one place per
kind of decision.

| Decision | The one place |
| --- | --- |
| which hostnames an application may route | `src/kubernetes/policy/applications.yaml` |
| which rights it holds (`records`, `checked-units`) | the same file |
| a repository deploying an application of another name | the same file |
| a service consenting to an application as a client | that service's manifest, `exposes ... to:` |
| who the MCP gateway admits to which tools | the gateway's `upstream/policy.yaml` |

An application absent from the policy file can deploy nothing that routes.
Every line there is a grant, and reviewing that file is reviewing what
applications may do. The generated view is [Policy](../reference/policy.md).

## How the chart is proved without applications

The chart is exercised on synthetic manifests, each named for the shape it
tests: a public web unit, an API with storage, a shared reader, a service
with an upstream chart. Admission is exercised with invented identities
(`contract-probe-*`). A test names a real application only when that name
is itself the policy under test.

An application learns what the chart refuses from its own pipeline, on its
own pull request, which is where the author is.

## What was rejected

- **Copies of application manifests as fixtures.** Stale within a day, and
  a coupling in the wrong direction.
- **A registry of applications in the platform** (name, repository,
  environments). Admission derives the namespace an identity may write from
  the identity itself; a list would only repeat it.
- **Grants spread by mechanism**: hostnames in one chart's values, the
  repository pairing inside an admission expression, rights in another
  chart's files. Three homes for one subject became one table per
  application.
- **Platform-run validation of every application on each chart change.** It
  would make this repository's pipeline depend on seven others. Each
  application pins a chart version and moves its pin when it chooses.

## What can go wrong

- **A chart change breaks an application at its next pin bump.** That is the
  intended place for the failure: in the application's pull request, with
  the changelog of the chart in hand. A breaking change is a major version.
- **A grant is forgotten.** A new public hostname without its line in the
  policy file is refused at admission, with a message naming `applicationHosts`, the derived map.
- **Someone adds an application name to a template "just this once".** The
  check that compares the tree with the grammar does not catch every case;
  review does. The test of any such line: is this name the platform's
  decision, and is it in the policy file?

## Where it lives

- The policy: `src/kubernetes/policy/applications.yaml` and `cluster.yaml`.
- Its enforcement: the `cluster` chart's RBAC and admission templates,
  proved by `specs/specs/admission/app-deployer-ownership/`.
- The synthetic manifests: `src/kubernetes/charts/manifest/ci/`.
- The shared workflows an application calls:
  [jterrazz/studio-actions](https://github.com/jterrazz/studio-actions).
