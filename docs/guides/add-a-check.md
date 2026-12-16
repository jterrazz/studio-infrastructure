# Adding a check

How a unit says one more thing that must be true, and gets alerted when it is
not. Why checks are cut this way is [Health](../concepts/health.md); every key
is [the manifest reference](../reference/manifest.md#health).

## Before writing one

- **Is it already covered?** A route gets an `http` check from its smoke
  contract, and a `kind: mcp` entry an `mcp` check, without a line.
- **Is it a rule instead?** A fact whose alert already names its culprit (a
  certificate's expiry, a scrape target down, a crash loop) is a rule of
  `host/`, never also a check.
- **Is it a probe instead?** Restarting the pod fixes it: `health.probes`.
  Only an outside observer should be told: a check.

Only service checks notify. Internal tools and staging always warn. See
[Alerting](../concepts/alerting.md) for the external verdict. After changing
a service manifest run `make alerts-reference` and review the generated rows.

## Pick the kind

| The fact                                         | Check                                                          |
| ------------------------------------------------ | -------------------------------------------------------------- |
| the unit answers on a path                       | `http: { connection: <entry>, path: /readyz }`                 |
| its answer holds a field, or a fresh timestamp   | `http` with `match: { ready: true }`, `maxAge: { lastSync: 15m }` |
| a listener `exposes` does not name answers       | `http` or `tcp` with `workload:` (and `port:`)                 |
| an MCP server lists its tools                    | `mcp: { connection: <entry>, minTools: 1 }`                    |
| a series VictoriaMetrics holds crosses a line    | `metric: { query: ..., below: 1 }`, `absent: ok` for a counter that exists only after a failure |

Then `level` (`service` if the unit is down without it, `detail` if it says
why), `severity` (`critical` when users are affected now or within hours,
`warning` otherwise) and, if needed, `for` (5m by default; `0m` for a fact that
is never a blip).

```yaml
health:
  checks:
    - name: github-sync
      level: service
      severity: warning
      for: 15m
      http:
        connection: web
        path: /api/sync/status
        match: { syncEnabled: true, conflictCount: 0 }
        maxAge: { lastPullOkUtc: 15m }
```

## The rules a check cannot break

- **Read-only**: `method` is `GET` or `HEAD`. Proving a route that takes a POST
  is the smoke contract's job, from outside, never a check's.
- **Its own unit**: a target is a `connection` of the unit, or one of its
  workloads; the chart dials that workload's Service in the unit's namespace,
  and admission refuses anything else.
- **No credential**: the prober sends none. A fact that needs one is an
  endpoint the unit exposes itself, doing the work with its own access and
  answering healthy or not, nothing sensitive.
- **`path` is the workload's own**, past any prefix its route strips.
- **`match` paths** are dotted, a bracketed number indexing a list:
  `data[0].object` (the schema refuses `data.0`).

## Prove it

`make check` renders it (an unknown key or a second target fails), and
`kubectl get record <unit> -n <namespace> -o yaml` shows it resolved after the
deploy. Within a minute its series `studio_check_success{check="<name>"}` is in
VictoriaMetrics, and the portal (`portal.internal.jterrazz.com`) shows it.
