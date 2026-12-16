# Add an alert

1. State the harm, the owner, the first useful action and how to confirm
   recovery in the unit README under **Alerts**. Check the [index](../reference/alerts.md)
   for an existing signal with that action.
2. For a service verdict or a diagnostic, [add a check](add-a-check.md).
   Test the check against a healthy response, failure, timeout and recovery.
   A derived route can already cover the same path. Compare the rendered
   Record, including its Host header.
3. For an independent time series, add a group under the owner's
   `telemetry/alerts/`. Keep its UID stable across edits. Give the panel and
   rule the same query and units. Include the action, summary, value,
   runbook link and dashboard and panel identifiers. Keep changing values
   out of labels. Choose a [severity](../concepts/alerting.md).
4. Set `execErrState: Error` and choose the empty result explicitly.
   Use `NoData` when a measurement should exist. Use `OK` for sparse
   occurrences only with a separate check on the producer. Test losing
   one identity while the others remain present.
5. For a metric, put cases in `tests/<group>.cases.yaml` beside the unit.
   Use the same UID, input series and minute offsets as in the
   [ingress cases](../../src/kubernetes/host/tests/ingress.cases.yaml).
   Cover equality, both sides of the boundary, the pending period and
   recovery. For logs, add matching lines and close misses to the
   [isolated receiver](../../src/kubernetes/services/telemetry/grafana/tests/receiver.py).
6. Run `make alerts-reference`, `make check` and `make test-alert-engine`.
   Confirm that moving the threshold or shortening the delay breaks a case.
   Restore the intended rule. The receiver is local to the test network.
7. For an authorized release, resolve incidents before a change of identity
   or channel. Compare delivered UIDs with active rules and fresh samples
   after provisioning. Verify the panel opens on the affected series.
   The migration allows one loss of Grafana state history. Keep a record of
   open incidents and receipt times before it.
