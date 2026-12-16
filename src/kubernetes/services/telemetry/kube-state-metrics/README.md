# kube-state-metrics

The state of the cluster's objects as metrics: Deployments, pods, Jobs, volumes,
namespaces, and the sync state of every InfisicalSecret. VictoriaMetrics scrapes it on
port 8080. Nobody opens it; most alert rules and many checks read what it produces.

## Why it is here

The kubelet says how a container behaves; only the API server knows what was asked for.
"Zero available replicas of two wanted", "a Job failed", "a volume is not bound" are
facts of the objects, and this exporter is what turns them into series ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)). The
host unit's workload rules and every `postgres` or `redis` detail check of a unit
are queries over it.

## How it works

It lists and watches a chosen set of object kinds through the API server and serves
their state on `/metrics`. Ten collectors are on: the kinds a panel or a rule reads.
Secrets, ConfigMaps, leases and the rest were series nobody queried.

One custom resource is added: InfisicalSecret. It yields `studio_infisical_object` and
`studio_infisical_sync`, which carry the object's name, namespace and whether the
operator is ready to sync it. That is what the rule `infisical-secret-not-synced`
reads.

## Boundaries

- It reads objects through the API server and serves VictoriaMetrics alone.
- It never lists Secrets. For InfisicalSecret it reads the object and its condition,
  never a value.
- It holds no state: a restart loses nothing but a scrape.

## What was rejected

- **Every collector on.** The default set stored series for kinds no panel reads.
- **A tcp check on each datastore.** A check that dials a database opens a flow to it
  to learn what its own probe already says. Units read
  `kube_deployment_status_replicas_available` here instead.
- **Scraping its self-metrics port.** Unannotated, the endpoints job scraped 8081 too;
  the Service is annotated for 8080 alone.

## What can go wrong

- **Rules go quiet when it stops.** Sparse series such as crash loops exist only while
  something is wrong. If the exporter is down they are absent, which reads as healthy.
  The `cluster-state-fresh` check is what covers that.
- **A wave of "missing workload" alerts** at once is usually this exporter or its
  scrape, not the workloads.
- **A lost list permission** on InfisicalSecret silences the secret sync rule.

## Not in code

- The series named `studio_infisical_*` are produced here, not by the operator.
- Changing the collectors list changes which rules can fire: check the host unit's
  rule files before removing one.

## Alerts

This unit owns no rule file; the rules that read its series belong to the host unit and
to Infisical.

### cluster-state-fresh

Why: the workload rules read series that exist only while this exporter runs. Without
it a crash loop or a failed Job produces no series, and silence would read as health.

Respond: check the exporter's pod and its scrape target before investigating any
workload alert. Recovery is a pod count that matches the cluster.

### volumes-bound

Why: explains a workload that will not start. A PersistentVolume that is not Bound
means a claim and its volume stopped matching, typically after a rename.

Respond: compare the volume's `claimRef` with the claim; never delete the data
directory.

### volumes-retained

Why: explains a data-loss risk before it happens. A volume whose reclaim policy is not
`Retain` would be erased with its claim.

Respond: find which release rendered it and fix the policy before touching the claim.
