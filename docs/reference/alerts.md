# Alerts

Run `make -s generate VIEW=alerts` for every platform rule and check with
its owner, threshold delay, severity and runbook. The command renders
Records locally. Both service and detail checks notify.

Without Grafana or Helm, search by rule UID or check name in the checkout.
The owner's README explains the failure under **Why** and the recovery
procedure under **Respond**.

```bash
git grep -n '^### host-restore-unproven$' -- 'src/kubernetes/**/README.md'
```

[Respond to an alert](../guides/respond-to-an-alert.md) covers delivery
failures. [Add an alert](../guides/add-an-alert.md) describes the checks
that `make check-alerts` applies to the index and its sources.

## Applications and external monitors

Each application publishes its own [Record](records.md) per environment and
keeps its rules in its own repository, so its entries are in its README. Open
the unit in Studio OS for its current checks. See the
[prober](https://github.com/jterrazz/studio-prober/blob/main/README.md#alerts)
(the generic rule and its own four), the
[relay](https://github.com/jterrazz/studio-alerts/blob/main/docs/README.md),
[signews-api](https://github.com/jterrazz/signews-api/blob/main/README.md#alerts),
[signews-web](https://github.com/jterrazz/signews-web/blob/main/README.md#alerts),
[jterrazz-web](https://github.com/jterrazz/jterrazz-web/blob/main/README.md#alerts)
and [Studio
OS](https://github.com/jterrazz/studio-os/blob/main/README.md#alerts).

Better Stack has five public monitors and two heartbeats, **Alerting** and
**Infrastructure**. [Connect alert monitors](../guides/connect-alert-monitors.md)
lists their targets, deadlines and the separate CI webhook.
The request budgets of the public journeys are [the objectives](slo.md).
