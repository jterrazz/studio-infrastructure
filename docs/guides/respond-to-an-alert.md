# Respond to an alert

1. Open the public monitor and the [unit instructions](../reference/alerts.md).
   Record the first failure time, environment and last known success. When
   several journeys fail together, start with the tunnel, node and ingress.
   A green public result can coexist with a broken internal dependency.
2. For a service failure, inspect the failing check and its details in Studio OS.
   Compare the latest complete cycle with the Record and the latest
   `studio_check_success` sample per namespace, unit and check. Look for an
   absent identity after a restart. Confirm the affected endpoint directly.
3. For `DatasourceError`, check query access and the shared source first.
   For `DatasourceNoData`, inspect the named rule, environment, recent
   scrape targets and producer activity. If provisioning stopped, compare
   the UID sets in alert ConfigMaps, mounted files and Grafana. Allow the
   sidecar to catch up. Resolve missing or paused rules before cleanup.
4. For a missed alert heartbeat, inspect the last fresh cycle, rule state,
   notification failures and delivery outcomes. Check DNS, channel membership,
   permission to read and write, and rate limits. Reconcile absent messages
   and replies. A fresh ping confirms reads only. For a missed Watch heartbeat,
   compare the scheduled run with both job conclusions and the final ping.
   A green manual run leaves the scheduled deadline unchanged.
5. For CI, open the linked run and check the first failed job and intended
   targets. Compare each deployed image digest and readiness with the plan.
   A skipped or cancelled run needs checking when a release was expected.
6. Verify recovery from the original vantage point. Confirm a fresh sample,
   a resolved message and its thread, or the external recovery email.
   For a pipeline incident, check the newest public item separately. Record
   the impact, remedy and evidence without credentials or webhook bodies.
