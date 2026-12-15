# Health

How the estate knows it works: each unit says what healthy means, one prober
checks it, Grafana alerts, the portal shows. Why the roles are cut this way is
[ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md);
the keys are [the manifest reference](../reference/manifest.md#health), the
published shape [Records](../reference/records.md), and adding one
[Add a check](../guides/add-a-check.md).

## Two readers, two questions

`health` in a manifest has two parts, read by two different things:

- **`probes`** are the kubelet's: should this container be restarted
  (`alive`), and may it take traffic (`ready`)? `alive` judges the process and
  nothing it depends on: a liveness probe that fails on a database restarts a
  healthy process and hides the outage behind a crash loop (OpenPanel's did).
- **`checks`** are the prober's: should someone be told? A check judges the
  unit from outside its pod, through its Service, and becomes one alert when
  it fails for its `for`.

A check is `http` (status, content type, JSON fields, a timestamp's age),
`tcp`, `mcp` (connect, then `tools/list`, never a tool call) or `metric` (a
query against VictoriaMetrics, below or above a threshold). Its `level` says
whether the unit is down without it (`service`) or the check explains why
(`detail`); its `severity` picks the Slack channel (`critical`, `warning`).

## The path of a check

```text
manifest.yaml  health.checks ──► charts/manifest ──► Record (one per unit, in its namespace)
                                                        │ list records
                                   studio-prober ◄──────┘
                                        │ dials each check's Service, every 60 s
                                        ▼
                     /metrics: studio_check_success, studio_check_firing
                                        │ scraped
                                        ▼
         VictoriaMetrics ──► Grafana: one generic rule ──► studio-alerts ──► Slack
                       └───► studio-portal: the estate, unit by unit
```

Nothing in it lists a unit. The chart turns each declaration into a Record;
the prober lists Records and runs what they say; the one Grafana rule
(shipped by the prober, over its own metric) fires per failing check, by its
labels. A unit added yesterday is checked today, a service, an application or
an MCP server alike.

What a unit gets without writing anything: a route gets an `http` check from
its smoke contract, and a `kind: mcp` entry an `mcp` check. A fact that
already has a rule naming its culprit (a certificate, a scrape target, a crash
loop) stays a rule of `telemetry/platform`, never also a check.

## The boundaries

| Role                    | Owner                                       | What it may not do                             |
| ----------------------- | ------------------------------------------- | ---------------------------------------------- |
| say what healthy means  | the unit                                     | check another unit                             |
| publish it              | the chart, as a Record                       | be overridden by another namespace's writer    |
| run it                  | `studio-prober`                              | hold a credential, write, reach an undeclared port |
| store and alert         | VictoriaMetrics, Grafana, studio-alerts      | know a unit by name                            |
| show                    | `studio-portal`, Grafana                     | store a state of its own                       |

These hold by construction, not by convention:

- **A check never writes.** `method` is `GET` or `HEAD`, in the manifest
  schema and in the Record's CRD; the API server refuses a Record with a POST.
- **A check dials its own unit.** Its target is a Service of the Record's
  namespace, which the policy `record-identity` enforces for every writer. No
  namespace can aim the prober elsewhere, or make another unit look healthy.
- **A detail check is the unit's own endpoint**, which does its work with its
  own credentials and answers healthy or not, nothing sensitive. It is not
  routed by Traefik; the prober reaches it by a NetworkPolicy derived from the
  declaration: declaring a check consents to being probed on that port alone.
- **The prober has nothing to steal**: no Secret, no token but the one that
  lists Records, and an egress that reaches the ports checks name, the API
  server and VictoriaMetrics, nothing else.
- **Records are listed, never read one by one or watched**: `record-reader`
  grants `list records` alone, to the two Applications `files/grants.yaml`
  names. The portal and the prober read nothing else of the cluster.

## What is not there yet

- The prober and the portal still list ConfigMaps (their branches predate the
  Record); both must read Records before they deploy. Until the prober runs,
  the rules of `telemetry/platform` are what alerts.
- VictoriaMetrics' port takes deletions as well as queries, with no key: the
  two readers it admits could write. A read-only door is open work.
- A notification failure cannot announce itself: if Slack or the relay is
  down, the alert about it takes the same road. Only a heartbeat watched from
  outside the machine would.
- Some checks wait on code elsewhere (a freshness gauge in signews-api, a
  delivery counter in studio-alerts, metrics nobody scrapes yet): the list is
  in [MIGRATION-NOTES.md](../../MIGRATION-NOTES.md).
