# Health

How the estate knows it works: each unit says what healthy means, one prober
checks it, Grafana alerts, Studio OS shows. Why the roles are cut this way is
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
  unit from outside its pod, through its Service, and records a failure after
  its confirmation period.

A check is `http` (status, content type, JSON fields, a timestamp's age),
`tcp`, `mcp` (connect, then `tools/list`, never a tool call) or `metric` (a
query against VictoriaMetrics, below or above a threshold). Its `level` says
whether the unit is down without it (`service`) or the check explains why
(`detail`). Only service checks notify. Their severity selects the channel.
See [Alerting](alerting.md) for the public verdict and external witnesses.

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
                       └───► studio-os: the estate, unit by unit
```

The prober and Studio OS each read Records. Studio OS is available on the
tailnet at `os.internal.jterrazz.com`.

Nothing in it lists a unit. The chart turns each declaration into a Record;
the prober lists Records and runs what they say; the one Grafana rule
(shipped by the prober, over its own metric) fires per failing service check, by its
labels. A unit added yesterday is checked today, a service, an application or
an MCP server alike.

What a unit gets without writing anything: a route gets an `http` check from
its smoke contract, and a `kind: mcp` entry an `mcp` check. A fact that
already has a rule naming its culprit (a certificate, a scrape target, a crash
loop) stays a rule of `host/`, never also a check.

## The boundaries

| Role                    | Owner                                       | What it may not do                             |
| ----------------------- | ------------------------------------------- | ---------------------------------------------- |
| say what healthy means  | the unit                                     | check another unit                             |
| publish it              | the chart, as a Record                       | be overridden by another namespace's writer    |
| run it                  | `studio-prober`                              | hold a credential, write, reach an undeclared port |
| store and alert         | VictoriaMetrics, Grafana, studio-alerts      | know a unit by name                            |
| show                    | `studio-os`, Grafana                     | store a state of its own                       |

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
  grants `list records` alone, to the two Applications `files/generated/grants.yaml`
  names. Studio OS and the prober read nothing else of the cluster.
