# Add a check

How a unit declares one more thing that must be true about it, so that the
prober verifies it every minute, Studio OS shows it, and a failure reaches the
right channel.

> **For:** the owner of a unit, a service here or an application in its own
> repository. **Before:** [Health](../concepts/health.md).
> **Next:** [Add an alert](add-an-alert.md),
> [the manifest reference](../reference/manifest.md#health).

## When to use this

Use it when the fact reads "my unit keeps its promise" and can be verified by
calling the unit or reading its metric. Three cases look like a check and are
something else.

- **It is already covered.** An eligible route gets an `http` check from its smoke
  contract and a `kind: mcp` entry an `mcp` check, without a line.
- **It is a rule.** A fact whose alert names its culprit by a label (a
  certificate's expiry, a scrape target down, a crash loop) is a rule of
  `src/kubernetes/host/`, never also a check.
- **It is a probe.** If restarting the pod fixes it, it belongs to
  `health.probes`. A check is for what an outside observer should be told.

## 1. Pick the type

| The fact | Check |
| --- | --- |
| the unit answers on a path | `http: { connection: <entry>, path: /readyz }` |
| its answer holds a field, or a fresh timestamp | `http` with `match: { ready: true }`, `maxAge: { lastSync: 15m }` |
| a listener that `exposes` does not name answers | `http` or `tcp` with `workload:` (and `port:`) |
| an MCP server lists its tools | `mcp: { connection: <entry>, minTools: 1 }` |
| a series VictoriaMetrics holds crosses a line | `metric: { query: ..., below: 1 }` |

A `metric` check fails when its query returns no sample. Write `absent: ok`
only for a counter that exists only after a failure.

## 2. Name it, and say what it is worth

Name the check for the promise, in the affirmative: `api-answers`,
`pipeline-fresh`, `objects-ready`. A rule names a failure, a check names what
holds.

| Key | Write |
| --- | --- |
| `level: service` | the unit is down without it. It notifies |
| `level: detail` | it explains why a service check fails. Shown in Studio OS, never sent |
| `severity: critical` | outside harm now, or irreversible loss within hours. Counts in the public verdict |
| `severity: warning` | everything else: an internal tool, staging, a drift |
| `for` | how long it must fail before it counts: `5m` by default, `0m` for a fact that is never a blip |

Internal tools and staging always warn
([Alerting](../concepts/alerting.md#three-destinations-for-a-fact)).

```yaml
health:
  checks:
    - name: sync-fresh
      level: service
      severity: warning
      for: 15m
      http:
        connection: web
        path: /api/sync/status
        match: { syncEnabled: true, conflictCount: 0 }
        maxAge: { lastPullOkUtc: 15m }
```

## 3. Keep inside the four rules

- **Read-only.** `method` is `GET` or `HEAD`. Proving a route that takes a
  POST is the smoke contract's job, from outside.
- **Its own unit.** A target is a `connection` of the unit or one of its
  workloads. The chart dials that workload's Service in the unit's namespace,
  and admission refuses anything else.
- **No credential.** The prober sends none. A fact that needs one is an
  endpoint the unit exposes itself, doing the work with its own access and
  answering healthy or not, nothing sensitive.
- **`path` is the workload's own**, past any prefix its route strips.
  `match` paths are dotted, and a bracketed number indexes a list:
  `data[0].object`. The schema refuses `data.0`.

## 4. Give it a reason

Add a `### <check name>` entry with its `Why:` and `Respond:` paragraphs
under `## Alerts` of the unit's README, then regenerate the catalogue
([Add an alert, step 5](add-an-alert.md#5-give-it-a-reason-and-a-response)).
A derived check owes an entry too.

## Prove it

For a Service, run `make generate` first. The check changes the packaged
catalog, so bump the chart version and record its digest
([Develop](develop.md#before-you-commit)). Then refresh the pages.

```bash
make reference && make alerts-reference
make check
```

The render fails on an unknown key, a second target or a connection that does
not exist, and the regenerated [catalogue](../reference/alerts.md) shows the
row. After the deploy:

```bash
kubectl get record <unit> -n <namespace> -o yaml   # the check, resolved
```

Within a minute `studio_check_success{check="<name>"}` is in VictoriaMetrics
and Studio OS (`os.internal.jterrazz.com`) shows it. Then make it fail once on
purpose where that is safe, and watch `studio_check_firing` rise after `for`.

## If it goes wrong

- **The render names no `port`.** The workload declares none: add `port:` to
  the check.
- **It never appears in Studio OS.** The Record was refused: read the deploy
  log for `record-identity`, and the prober's `studio_prober_refused_checks`.
- **It fails with reason `body` or `content-type`.** The check reads what the
  workload answers on its Service, not what the route serves; compare with a
  request from inside the cluster.
- **It flaps.** Lengthen `for` before loosening the fact.
- **It passed while the unit was broken.** It proves only what it reads.
  Tighten `match`, or add a detail check behind it.
