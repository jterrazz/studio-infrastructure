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
- Its absence silences rules that treat no data as healthy
  (`platform-pod-crashloop`, `platform-deployment-unavailable`), which is why its own
  check is critical.

## Not in code

- An InfisicalSecret that stopped syncing is not visible yet: it needs a
  `customResourceState` entry.
