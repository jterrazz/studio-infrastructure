# The boundary

The platform knows an application in two ways only: what it grants it, and
what the application publishes about itself. It never holds a copy of an
application's files.

> **Change** · [Delivery](delivery.md) · **The boundary** ·
> [Sharing](sharing.md)

## Why the line exists

This repository once kept a copy of every application's manifest, to check that
the chart still rendered them. Within a day the copies were stale, tests carried
applications' names, and a change in someone else's repository could turn this
one red. A copy has two owners, and therefore none
([ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

## What crosses it

```mermaid
flowchart LR
  subgraph platform["This repository"]
    policy["Grants<br/>policy/applications.yaml"]
    chart["The published chart"]
  end
  subgraph app["An application's repository"]
    manifest["Its manifest, tests,<br/>dashboards and rules"]
  end
  subgraph cluster["The cluster"]
    adm["Admission"]
    record["The application's Record"]
  end

  chart -- "a version it chooses" --> manifest
  policy -- "what it may do" --> adm
  manifest -- "deploys as itself" --> adm
  adm --> record
```

- **Down: a chart**, versioned, that any application renders itself with.
- **Down: grants.** Its instances, the hostnames it may answer for, its share
  of memory, and any special right, such as listing Records.
- **Up: a Record**, live in the cluster, stating what it is, what it uses and
  how to check it.

The application's own CI validates its manifest, on its own pull request, where
its author is looking.

## Where an application may be named here

Only where its name is the platform's own decision.

| Decision | Its one place |
| --- | --- |
| what an application may do | `src/kubernetes/policy/applications.yaml` |
| a service accepts it as a client | that service's manifest, `exposes[].to` |
| which tools it may call | the MCP gateway's `upstream/policy.yaml` |
| what a private route answers without access | `src/kubernetes/policy/private-routes.yaml` |
| who carries the alerts, who gives the public verdict | the config of `grafana` and of `health`, which call the relay and the prober |

Anywhere else is a defect. In a template, a script or a test, ask: is this name
the platform's decision, and is it in one of these files?

So the chart is tested on invented manifests, each named for a shape: a public
site, an API with storage, a relay. A test names a real application only when
that name is the policy under test.

## What was rejected

- **Validating every application when the chart changes.** This pipeline
  would depend on seven others.
- **Grants spread over the files that enforce them.** There used to be three
  homes for one subject. Reviewing one table is reviewing what applications
  may do.

## What can go wrong

- **A hostname is not granted.** The application's pipeline reads the grants on
  `main` here and stops before it builds anything; admission would refuse it
  anyway. Add the line, deploy the platform, then the application.
- **A special right is missing**, such as `records`. The render fails. These
  rights travel in the chart, so it takes a new chart version and a new pin.
- **A new chart breaks an application.** It happens in its pull request, when
  it moves its pin. That is the intended place.

Each grant is explained in [Policy](../reference/policy.md). To cross the
boundary for the first time:
[Add an application](../guides/add-an-application.md).
