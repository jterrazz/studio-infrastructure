# kube-state-metrics

Turns the state of the cluster's objects into metrics: Deployments, pods, Jobs, volumes
and the sync of each secret. Most alert rules and many checks read what it produces.

Nobody opens it. VictoriaMetrics scrapes it on port 8080
([upstream](https://github.com/kubernetes/kube-state-metrics)).

## Why it is here

The kubelet knows how a container behaves. Only the Kubernetes API knows what was asked
for. "Two replicas wanted, none available", "this Job failed" and "this volume is not
bound" are facts of the API, and this exporter makes them readable
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

```mermaid
flowchart LR
  API["Kubernetes API<br/>objects and their state"] --> KSM["kube-state-metrics"]
  KSM --> VM[("victoria-metrics")]
  VM --> R["rules of host and Infisical"]
  VM --> C["checks: postgres, redis, volumes"]
```

It watches ten kinds of objects, those that a panel or a rule reads.

It also watches one kind that is not standard, `InfisicalSecret`. From it come
`studio_infisical_object` and `studio_infisical_sync`: which secrets are declared, and
whether each one is ready to sync. The rule
[`infisical-secret-not-synced`](../../secrets/infisical/README.md#infisical-secret-not-synced)
reads them.

## Boundaries

- **It never lists Secrets.** For an `InfisicalSecret` it reads the object and its
  condition, never a value.
- **It serves VictoriaMetrics alone.**
- **It holds no state.** A restart loses one scrape at most.

## What was rejected

- **Watching every kind of object.** It stored series that no panel reads.
- **A connection test on each database.** It would open a network flow to learn what the
  database's own probe already says. Units read the number of available replicas here
  instead.
- **Scraping its own metrics**, on port 8081. Nobody reads them, so only 8080 is
  annotated.

## What can go wrong

- **Silence looks like health.** Some series, such as crash loops, exist only while
  something is wrong. If this exporter stops, they are absent and the rules stay quiet.
  The check `cluster-state-fresh` covers that.
- **Many "missing workload" alerts arrive at once.** Suspect this exporter or its scrape
  before the workloads.
- **It loses the right to list `InfisicalSecret`.** The rule on secrets then goes silent.

## Not in code

- The `studio_infisical_*` series come from here, not from the Infisical operator.
- Before removing a kind from the list, read the rules of
  [host](../../../host/README.md). Some of them would never fire again.

## Alerts

The rules that read these series belong to host and to Infisical. This unit has only
checks.

### cluster-state-fresh

Why: the state of the cluster is no longer measured. A crash loop or a failed Job would produce no series, and the rules would read that silence as health.

Respond: check the exporter's pod and its scrape before looking at any workload alert.
Recovered when the number of pods it reports matches the cluster.

### volumes-bound

Why: a volume has lost its claim, so the workload that needs it may not start. This usually follows a rename.

Respond: compare the volume's `claimRef` with the claim. Never delete the data directory.
Recovered when the volume is `Bound`.

### volumes-retained

Why: a volume would be erased together with its claim, because its policy is not `Retain`. Nothing is lost yet, but one deletion would destroy a unit's data.

Respond: find which release rendered the volume, and fix its policy before touching the
claim. Recovered when every volume says `Retain`.
