# Add an alert

How a new fact becomes a notification: choosing the layer that should see it,
writing it as a check or a rule, proving its threshold, and giving it a reason
and a response in the catalogue.

> **For:** whoever owns a unit and wants to be told when it breaks.
> **Before:** [Alerting](../concepts/alerting.md), [Health](../concepts/health.md).
> **Next:** [Add a check](add-a-check.md), [the catalogue](../reference/alerts.md).

## When to use this

Use it when a failure would otherwise be found by a user, or too late. Do not
use it for a fact that calls for no gesture: that is a dashboard panel or a
detail check. Before writing anything, answer three questions in one sentence
each. If one has no answer, there is no alert yet.

- **Who is harmed, and when?**
- **What is the first gesture?**
- **What proves recovery?**

## 1. Find its one home

Search [the catalogue](../reference/alerts.md) for a signal that already
leads to the same gesture. Then take the first branch that fits.

```mermaid
flowchart TD
  Q1{"Visible only from<br/>outside the machine?"} -->|yes| L1["External monitor<br/>(the founder's)"]
  Q1 -->|no| Q2{"True only at a change,<br/>or from the runner?"}
  Q2 -->|yes| L4["A spec or a CI step"]
  Q2 -->|no| Q3{"My unit keeps its promise,<br/>verified by calling it<br/>or reading its metric?"}

  Q3 -->|yes| L2["A check<br/>health.checks"]
  Q3 -->|no| Q4{"A label names the culprit,<br/>or a trend, a ratio,<br/>a count of log lines?"}
  Q4 -->|yes| L3["A rule<br/>telemetry/alerts/"]
  Q4 -->|no| NO["Not an alert:<br/>a panel or a detail check"]
```

A check and a rule never say the same thing twice. A check states a promise
of one unit; a rule names a failure that a label identifies. A rule lives in
the folder of the unit that owns the data, and in `src/kubernetes/host/` when
no unit does.

## 2. Choose where it goes

| It is | Write |
| --- | --- |
| harm to an outside user now, or an irreversible loss within hours | `critical` |
| a drift, an internal tool, anything in staging | `warning` |
| an explanation of another alert | a check with `level: detail` |

`critical` is rare on purpose. In this repository two rules (the node's and
the Mac's disk) and one check (the tunnel) carry it, and the catalogue's
generator refuses another critical check until the list in
`src/scripts/alerts-reference.py` says so.

## 3. Write it

For a check, follow [Add a check](add-a-check.md) and come back at step 5.

For a rule, add it to a group file under the owner's `telemetry/alerts/`. A
file is one group, named by what its rules watch (`backups`, `workloads`,
`credentials`), never by the unit. The chart derives the folder and the group
name and refuses a file that writes either.

| Field | Rule |
| --- | --- |
| `uid` | `<unit>-<subject>-<state>`, kebab-case, at most 40 characters, unique in the estate; never a threshold or a severity. Keep it stable across edits: it is the incident's identity |
| `title` | the problem, as a noun phrase, without the unit and without a number: `Nightly export overdue` |
| `for` | written, even `0s`; `0s` only when the query carries its own window |
| `noDataState` | written. `NoData` when the measurement should exist; `OK` only for a counter born with a failure, and then something else watches its producer |
| `execErrState` | `Error`, always. The chart refuses `OK` |
| `labels.severity` | `critical` or `warning` |
| `annotations.summary` | the impact in one sentence: who suffers what |
| `annotations.value` | the evaluated number with its unit and its threshold |
| `annotations.action` | the first gesture, in the imperative |
| `annotations.runbook_url` | the rule's own heading in the owner's README, ending in `README.md#<uid>` |
| `annotations.__dashboardUid__`, `__panelId__` | a panel showing the same query in the same unit |

The query is three steps: an instant query `A`, a reduce `B` (`last`), a
threshold `C`. Keep to that shape: it is the one `make check-alerts` can
replay faithfully, and it refuses to translate anything else. Keep changing
values out of labels, or every change opens a new incident.

For the last segment of a new uid, prefer a word already in use, so that two
people name one state the same way: `down`, `failing`, `failed`, `stale`,
`low`, `filling`, `expiring`, `missing`, `missed`, `unavailable`, `burning`.
An existing uid is never renamed to fit: it is an identity.

## 4. Give it cases

A metric rule owes cases in `tests/<group>.cases.yaml` beside the unit, keyed
by its uid. Each case feeds synthetic series, one point per minute, and says
at which minutes the rule must fire and stay quiet.

```yaml
host-export-failed:
  series:
    studio_export_last_run_failed: 0 1 0
  expect:
    0m: []
    1m:
      - {}
    2m: []
```

Cover both sides of the threshold, the pending period and the recovery. A
uid needs at least one firing and one quiet case, and a cases file that names
a rule that no longer exists fails. Time starts in the year 2000, so
timestamps count from 946684800.

A log rule cannot be replayed this way. Add matching lines and near misses to
the isolated engine test instead
(`src/kubernetes/services/telemetry/grafana/tests/engine.py`).

## 5. Give it a reason and a response

In the unit's README, under `## Alerts`, add one entry named exactly like the
rule's uid or the check's name.

```markdown
### host-export-missed

Why: a night without an export run means a loss tomorrow costs two days
of data, and the timer fails silently.

Respond: read the journal of the export unit on the node, run the export
by hand, then confirm the last-run panel advances.
```

The `Why:` paragraph is copied into [the catalogue](../reference/alerts.md):
at most 300 characters, no table pipe. It states the risk or the dated
incident that makes this worth a notification, never the threshold.

## Prove it

```bash
make alerts-reference   # regenerate the catalogue with the new row
make check-alerts       # replay every threshold; refuse a stale catalogue
make test-alert-engine  # load the rules in two Grafana releases, deliver to a local receiver
```

Then break it on purpose: move the threshold or shorten the `for`, and
confirm a case goes red. Restore the rule. After the deploy, compare the rule
uids Grafana holds with the files, and open the panel from a test message.

## If it goes wrong

- **`needs a firing and a quiet case`**: the cases never cross the threshold,
  or never leave it.
- **`no ### <name> entry under Alerts`**: step 5 is missing, or the heading
  does not match the uid or the check name.
- **`Alerts entries that name no rule or check`**: a rule or a check was
  renamed or removed and its README entry stayed.
- **`Unexpected critical check`**: see step 2.
- **The render fails on a title**: it repeats the unit, or two rules of one
  folder share it and would reach Slack as one message.
- **A uid changed.** Grafana loses the rule's state history and an open
  incident keeps an orphan message. Resolve open incidents before a change of
  identity or channel.
