# kube-state-metrics

The state of the cluster's objects (Deployments, pods, PersistentVolumes, CronJobs) as
metrics, for VictoriaMetrics to scrape.

## Why it is here

Most metric checks and the platform's rules read it: a Deployment with no available
replica, a crash loop, a Job that failed
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## Boundaries

- It lists objects through the API server and serves `/metrics` to VictoriaMetrics alone.
- It holds no state.
- The cluster-state warning covers a missing exporter. Sparse series such as crash
  loops may disappear when it stops.
- It lists and watches InfisicalSecret objects. The new series carry only the
  object name, namespace and condition state. It has no access to Secret values.

## Alerts

Check scrape health and list permissions before investigating a wave of missing
workload metrics. Compare pod and Infisical object counts with their sources.
Confirm fresh series and inspect unbound volumes separately.
