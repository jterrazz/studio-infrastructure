# kube-state-metrics

Turns the state of the cluster into numbers: "two copies wanted, none running", "this job
failed", "this volume has no owner". Most alert rules read them
([upstream](https://github.com/kubernetes/kube-state-metrics)).

## Why it is here

A container can say how it behaves. Only the Kubernetes API knows what was asked for. This
exporter compares nothing and judges nothing. It makes the API's facts readable by a rule.

## How it works

It watches the API and shows the result as a page of metrics.
[VictoriaMetrics](../victoria-metrics/README.md) reads that page every minute.

- **Ten kinds of objects**, those that a panel or a rule uses. Watching every kind would store
  series nobody reads.
- **One extra kind, `InfisicalSecret`.** It says which secrets are declared and whether each
  one is ready to sync. The rule
  [`infisical-secret-not-synced`](../../secrets/infisical/README.md#infisical-secret-not-synced)
  depends on it. Those series, `studio_infisical_*`, come from here and not from Infisical.

Databases are checked this way too: the number of available copies comes from here, so nothing
needs a network path into the database.

## Its limits

- **It never lists Secrets.** For an `InfisicalSecret` it reads the state, never a value.
- **It keeps nothing.** A restart loses one reading at most.

## What can go wrong

- **Its silence looks like health.** Some series, such as crash loops, exist only while
  something is wrong. If this exporter stops, the rules stay quiet. The check
  `cluster-state-fresh` covers that.
- **Many "missing workload" alerts arrive at once.** Suspect this exporter before the
  workloads.
- **It loses the right to list `InfisicalSecret`.** The rule on secrets then goes silent.
- **Someone removes a kind from the list.** Read the [host](../../../host/README.md) rules
  first: some would never fire again.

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
