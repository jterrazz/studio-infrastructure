# Add an alert

Turn a failure into a message someone can act on. First decide whether it deserves one, then write
it, prove it, and break it on purpose.

## Does it deserve a message?

Answer three questions, in one sentence each. If one has no answer, make a dashboard panel instead.

1. **Who is harmed, and when?**
2. **What is the first thing to do?**
3. **What shows that it is over?**

Then run `make -s generate VIEW=alerts`, and look for an alert that already leads to the same action.

## Find its one home

The first yes wins.

| Question | Write |
| --- | --- |
| 1. Is it visible only from outside the machine? | an outside monitor, added by the maintainer |
| 2. Can only a deploy change it? | a test in `specs/` |
| 3. Does one unit keep its promise? | [a check](#declare-a-check), in its manifest |
| 4. Is it a trend, a ratio, log lines, or one culprit among many? | [a rule](#write-a-rule), for Grafana |
| 5. None of these | a dashboard panel |

A rule lives with the unit that owns the data, or in `src/kubernetes/host/` when none does. Never write
one fact as both a check and a rule: one problem would send two messages.

## Choose where it goes

Will someone outside be harmed now, or something lost for good within hours? Then it is `critical`.
Everything else is `warning`, including every internal tool and all of staging.

`critical` is rare on purpose, because a word used everywhere sorts nothing
([how alerts are sorted](../../src/kubernetes/services/telemetry/README.md#alerts)). Here, a new
critical check is refused until `tools/generate/alerts-reference.py` admits it.

## Declare a check

A check says "my unit keeps this promise". The prober, the program that asks, tries it every minute.
Studio OS shows it, and a lasting failure sends a message.

Three cases look like checks and are not:

| The case | What to do |
| --- | --- |
| An address, or an MCP server | nothing: it usually gets a check for free. Only write its [README entry](#give-it-a-reason-and-a-response), named after the connection |
| Restarting the program would fix it | a probe, in `health.probes`. Kubernetes restarts it |
| One fact about many things, such as disks or certificates | a rule, in `src/kubernetes/host/` |

The free check does not exist if the route's smoke test is off or is a `POST`, or if the route only
redirects.

### Choose its type

| The promise | Write |
| --- | --- |
| It answers | `http: { connection: <entry>, path: /readyz }` |
| Its answer holds a value, or a recent date | `http`, with `match: { ready: true }` or `maxAge: { lastSync: 15m }` |
| A port that `exposes` does not name answers | `http` or `tcp`, with `workload:` and `port:` |
| An MCP server lists its tools | `mcp: { connection: <entry>, minTools: 1 }` |
| A metric stays on the right side of a line | `metric: { query: ..., below: 1 }` |

A `metric` check fails when its query finds nothing. Write `absent: ok` only for a counter that appears
with the first failure.

### Write the check

```yaml
health:
  checks:
    - name: sync-fresh
      level: service
      severity: warning
      for: 15m
      http:
        workload: openknowledge-server
        path: /api/sync/status
        match: { synced: true }
        maxAge: { lastPullOkUtc: 15m }
```

| Key | Choose |
| --- | --- |
| `name` | what is true when all is well: `api-answers`, `sync-fresh` |
| `level` | `service` if the unit is down without it, `detail` if it explains why. Both send a message |
| `severity` | `critical` or `warning`, as above |
| `for` | how long it must fail before it counts. Five minutes by default |

Four limits keep a check harmless:

- **It only reads**: `GET` or `HEAD`.
- **It calls its own unit**, never another.
- **It sends no credential.** If the fact needs one, add an address to your program that does the work
  and answers only whether it is well.
- **Its path is the program's own**, not the one the public address shows. In `match`, a list index
  goes in brackets: `data[0].object`.

In this repository, a check also needs a [new chart version](develop.md#before-you-commit), then
`make generate`.

## Write a rule

Add it to a file in the owner's `telemetry/alerts/`. One file is one group, named after what it watches:
`backups`, `workloads`, `credentials`.

**The query has three steps**: `A` asks, `B` keeps the last value, `C` compares it with a threshold. Keep
that shape, because `make check-alerts` can replay no other.

| Field | Write |
| --- | --- |
| `uid` | `<unit>-<subject>-<state>`, 40 characters at most. It is the incident's identity: never rename it |
| `title` | the problem, without the unit's name or a number: `Nightly export overdue` |
| `for` | always, even `0s`. Use `0s` only if the query has its own time window |
| `noDataState` | `NoData` if the measure should exist. `OK` only for a counter born with a failure, and then something else must watch its source |
| `execErrState` | `Error`, always |
| `labels.severity` | `critical` or `warning` |

End a new `uid` with a state already in use: `down`, `failing`, `failed`, `stale`, `low`, `filling`,
`expiring`, `missing`, `missed`, `unavailable`, `burning`. Keep changing values out of the labels, or
each change opens a new incident.

**The annotations are the message.** Write them for someone reading a phone.

| Annotation | Write |
| --- | --- |
| `summary` | who suffers what, in one sentence |
| `value` | the number, its unit and its threshold |
| `action` | the first thing to do, as an order |
| `runbook_url` | its entry in the owner's README: `README.md#<uid>` |
| `__dashboardUid__`, `__panelId__` | the panel that shows the same query |

### Give it cases

A metric rule needs cases, in `<unit>/tests/<group>.cases.yaml`. Each one feeds it invented values, one
per minute, and says when it fires.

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

Cover both sides of the threshold, the waiting period and the recovery. Time starts in the year 2000, so
a timestamp counts from 946684800.

A rule on logs cannot be replayed this way. Add lines that match, and lines that almost match, to
`src/kubernetes/services/telemetry/grafana/tests/engine.py`.

## Give it a reason and a response

In the owner's README, under `## Alerts`, add one entry with the exact name of the rule or check. The
message links to it.

```markdown
### host-export-missed

Why: a night without an export means a loss tomorrow costs two days of data, and
the timer fails silently.

Respond: read the export's journal on the node and run it by hand. Recovery is the
last-run panel advancing.
```

- **`Why:`** says who suffers and what is at stake, in 300 characters at most, without a `|`. Do not
  repeat the threshold.
- **`Respond:`** gives the first thing to do, then what shows that it is over.

## Prove it

```sh
make check-alerts    # replay the cases, check the README entries
make test            # load the rules in a real Grafana, deliver to a test receiver
```

**Then break it on purpose.** Move the threshold, see a case turn red, and put it back. An alert nobody
has seen fire is a guess.

After the deploy:

- **a check** is green in Studio OS within a few minutes, and
  `kubectl get record <unit> -n <namespace> -o yaml` shows it with its address;
- **a rule** is in Grafana, and its panel opens.

## If it goes wrong

| What you see | Why |
| --- | --- |
| `needs a firing and a quiet case` | the cases never cross the threshold, or never come back |
| `no ### <name> entry under Alerts` | its README entry is missing, or its title differs from the name |
| `Alerts entries that name no rule or check` | a rule was removed and its entry stayed |
| `Unexpected critical check` | see [where it goes](#choose-where-it-goes) |
| The render refuses a title | it repeats the unit, or another rule of the folder has it |
| The render asks for a `port` | the workload declares none: add `port:` to the check |
| It never appears in Studio OS | its Record, the unit's entry in the cluster, was refused. Look for `record-identity` in the deploy's log |
| It fails with `body` or `content-type` | it reads the program's answer, not the public address's. Compare with a request from inside the cluster |
| It fires and clears again and again | lengthen `for` before you loosen the promise |
| It passed while the unit was broken | it proves only what it reads. Tighten `match` |
| An old message never turns green | the `uid` changed while it was open. Confirm the fact, then close it by hand |

## Next

- [An alert arrived](operate.md#an-alert-arrived): what the person who receives it does.
- [Telemetry](../../src/kubernetes/services/telemetry/README.md): how a failure becomes a message.
