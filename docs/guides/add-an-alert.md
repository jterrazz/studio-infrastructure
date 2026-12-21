# Add an alert

How a failure becomes a message someone can act on: choose what should watch it,
write it, prove its threshold, and say what to do when it fires.

> Before: [Alerting](../concepts/alerting.md). See also:
> [what already exists](../reference/alerts.md).

## Before you write anything

Answer three questions, in one sentence each. If one has no answer, there is no
alert yet: make it a dashboard panel.

1. **Who is harmed, and when?**
2. **What is the first gesture?**
3. **What proves recovery?**

Then run `make -s generate VIEW=alerts` and look for an alert that already leads
to the same gesture.

## 1. Find its one home

Take the first yes.

```mermaid
flowchart TD
  Q1{"Visible only from<br/>outside the machine?"} -->|yes| L1["External monitor<br/>the founder adds it"]
  Q1 -->|no| Q2{"Can only change<br/>with a deploy?"}
  Q2 -->|yes| L4["A test in specs/"]
  Q2 -->|no| Q3{"One unit keeps<br/>its promise?"}

  Q3 -->|yes| L2["A check"]
  Q3 -->|no| Q4{"A trend, a ratio, log lines,<br/>or one culprit among many?"}
  Q4 -->|yes| L3["A rule"]
  Q4 -->|no| NO["A dashboard panel"]
```

For a check, follow [Add a check](add-a-check.md) and stop here. The rest of this
page is about rules.

A rule lives with the unit that owns the data, or in `src/kubernetes/host/` when no
unit does. Never write the same fact as both a check and a rule.

## 2. Choose where it goes

| It is | Severity |
| --- | --- |
| harm to someone outside now, or a loss that cannot be undone within hours | `critical` |
| a drift, an internal tool, anything in staging | `warning` |

`critical` is rare on purpose. In this repository, three rules (the node's disk, the
Mac's disk, sustained 503s) and one check (the tunnel) carry it. A new critical
check is refused until `tools/generate/alerts-reference.py` lists it.

## 3. Write the rule

Add it to a file under the owner's `telemetry/alerts/`. One file is one group,
named by what it watches: `backups`, `workloads`, `credentials`.

**The query has three steps**: an instant query `A`, a reduction `B` to the last
value, a threshold `C`. Keep that shape, because `make check-alerts` replays no
other.

| Field | Write |
| --- | --- |
| `uid` | `<unit>-<subject>-<state>`, 40 characters at most. It is the incident's identity: never rename it |
| `title` | the problem, without the unit's name or a number: `Nightly export overdue` |
| `for` | always, even `0s`. Use `0s` only if the query has its own time window |
| `noDataState` | `NoData` if the measure should exist. `OK` only for a counter born with a failure, and then something else must watch its producer |
| `execErrState` | `Error`, always |
| `labels.severity` | `critical` or `warning` |

End a new `uid` with a state already in use: `down`, `failing`, `failed`, `stale`,
`low`, `filling`, `expiring`, `missing`, `missed`, `unavailable`, `burning`. Keep
changing values out of the labels, or each change opens a new incident.

**The annotations are the message.** Write them for someone reading a phone.

| Annotation | Write |
| --- | --- |
| `summary` | who suffers what, in one sentence |
| `value` | the number, its unit and its threshold |
| `action` | the first gesture, in the imperative |
| `runbook_url` | the entry of step 5: the owner's `README.md#<uid>` |
| `__dashboardUid__`, `__panelId__` | the panel that shows the same query |

## 4. Give it cases

A metric rule needs cases in `<unit>/tests/<group>.cases.yaml`. Each one feeds
invented values, one per minute, and says at which minutes the rule fires.

```yaml
host-export-failed:
  series:
    studio_export_last_run_failed: 0 1 0
  expect:
    0m: []       # quiet
    1m:
      - {}       # fires once
    2m: []       # quiet again
```

Cover both sides of the threshold, the waiting period and the recovery. Time
starts in the year 2000: a timestamp counts from 946684800.

A log rule cannot be replayed this way. Add matching and near-matching lines to
`src/kubernetes/services/telemetry/grafana/tests/engine.py` instead.

## 5. Give it a reason and a response

In the owner's README, under `## Alerts`, add one entry with the exact name of the
rule or check.

```markdown
### host-export-missed

Why: a night without an export means a loss tomorrow costs two days of data, and
the timer fails silently.

Respond: read the export's journal on the node and run it by hand. Recovery is the
last-run panel advancing.
```

- **`Why:`** says who suffers and what is at stake, in 300 characters at most. Do
  not repeat the threshold.
- **`Respond:`** gives the first gesture, then what proves recovery.

## Prove it

```bash
make check-alerts    # replay the cases, check the runbooks
make test            # load the rule in a real Grafana, deliver to a test receiver
```

Then break it on purpose: move the threshold and confirm that a case turns red.
Restore it. After the deploy, check that Grafana holds the rule and that its panel
opens.

## If it goes wrong

| Message or symptom | Meaning |
| --- | --- |
| `needs a firing and a quiet case` | the cases never cross the threshold, or never come back |
| `no ### <name> entry under Alerts` | step 5 is missing, or its heading differs from the name |
| `Alerts entries that name no rule or check` | a rule was removed and its entry stayed |
| `Unexpected critical check` | see step 2 |
| The render refuses a title | it repeats the unit, or another rule of the folder has it |
| An old message never turns green | the `uid` changed while it was open. Confirm the fact, then close it by hand |
