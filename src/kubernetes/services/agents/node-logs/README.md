# Node logs

One reader per node follows the files in `/var/log/pods`. The process
has no Langfuse credential, application listener or internet egress.
It reads pod metadata from Kubernetes, filters environment dumps,
parses Traefik access records and writes to VictoriaLogs.

## Boundaries

The read-only log mount and the writable offset directory are its only
host paths. The receiver name and offset directory must survive upgrades.
The Recreate strategy lets one writer hold the offset database at a time.
On an empty cluster the collector starts at the beginning of each file.

## What can go wrong

If exports stop, inspect the node-logs pod, its offset lock and access
to VictoriaLogs. Keep the offset directory intact to avoid replays.

## Alerts

### exporting-logs

Why: every pod log passes here. Two rules of cli-proxy-api read logs and treat no data
as healthy, so silent log loss would hide a refused model credential.

Respond: grep the collector's logs for `permission denied` and export failures, then
check VictoriaLogs. Recovery is a recent line from the affected pod in the store.
