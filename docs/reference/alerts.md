# Alerts

Where to find any alert, and what to do about it. An alert has arrived? Go to
[Respond to an alert](../guides/respond-to-an-alert.md).

## The platform's

```bash
make -s generate VIEW=alerts
```

This lists every rule and check with its owner, delay, severity and runbook. The runbook
is in the owner's README, under Alerts: **Why** says what is at stake, **Respond** what to
do. Without Helm, search for its name:

```bash
git grep -n '^### host-restore-unproven$' -- 'src/kubernetes/**/README.md'
```

## The applications'

Each keeps its rules, checks and runbooks in its own repository:
[signews-api](https://github.com/jterrazz/signews-api/blob/main/README.md#alerts),
[signews-web](https://github.com/jterrazz/signews-web/blob/main/README.md#alerts),
[jterrazz-web](https://github.com/jterrazz/jterrazz-web/blob/main/README.md#alerts),
[studio-prober](https://github.com/jterrazz/studio-prober/blob/main/README.md#alerts),
[studio-alerts](https://github.com/jterrazz/studio-alerts/blob/main/docs/README.md),
[studio-os](https://github.com/jterrazz/studio-os/blob/main/README.md#alerts).

The rule that turns any failing check into a message belongs to `studio-prober`. Studio OS
shows the current state of every check.

## Outside the machine

Better Stack holds five monitors and two heartbeats, listed in
[Connect alert monitors](../guides/connect-alert-monitors.md).

The request budgets of the public sites are [the objectives](slo.md). To add an alert,
follow [Add an alert](../guides/add-an-alert.md).
