# Alerting

An alert is a request for action, addressed to one person. This page explains
which facts become a notification, which stay on a screen, who sends each one
and by which road, and how the road itself is watched. The catalogue of what
exists is [the alerts reference](../reference/alerts.md).

> **For:** whoever receives the notifications, and anyone about to add one.
> **Before:** [Architecture](architecture.md), [Health](health.md).
> **Next:** [Add an alert](../guides/add-an-alert.md),
> [Respond to an alert](../guides/respond-to-an-alert.md),
> [Connect alert monitors](../guides/connect-alert-monitors.md).

## Why it exists

Four facts about this estate decide every rule below.

- **One human.** There is no rotation and no escalation. Each notification
  costs the founder's whole attention, and one that asks for nothing trains
  him to ignore the channel.
- **One machine.** The cluster, Grafana, the prober and the relay die
  together. On 2026-12-15 an undervoltage reset took the Mac down for 22
  minutes, and nothing that runs on it could say so.
- **Downtime is acceptable, data loss is not.** Urgency is never "it stopped
  answering". It is "someone other than the founder suffers it", or
  "something irreversible is approaching".
- **Telemetry is not backed up.** Losing the history of a metric is accepted.
  Being blind without knowing it is not.

Before the rework of 2026-12-16, 44 of the 69 checks were `critical`. The word
sorted nothing, a database and the service it stops woke the same person
twice, and every check reached Slack under one identical title.

## How it works

### Three destinations for a fact

One question sorts everything: what does the founder do when he reads it?

| Destination | A fact goes there when | Acted on | Where |
| --- | --- | --- | --- |
| Interruption, `critical` | an outside user is harmed now, or an irreversible loss lands within hours; a precise gesture exists; waiting makes it worse | when seen | `#alerts-critical`, the first post mentions the channel; the external monitor |
| Ticket, `warning` | a drift, a degradation, an internal tool down, a shrinking margin; a gesture exists; tomorrow is soon enough | within the working day | `#alerts-warning`, never a mention |
| Display, no notification | it explains a symptom, or calls for no gesture | when read | Studio OS (detail checks), Grafana dashboards |

There is no `info` level: what calls for no gesture is not an alert
([ADR-028](../decisions/028-an-alert-is-one-slack-message-that-resolves-in-place.md)).
Two consequences follow, and the catalogue applies both.

- **A tool only the founder and his agents use is never critical**: Kaneo,
  Paperclip, OpenKnowledge, Studio OS, Grafana, the MCP gateway, the registry.
  He finds out by using it. The alert saves him the diagnosis, not the
  discovery.
- **A cause is never notified beside its symptom.** A database with no replica
  and the API that fails without it are one outage, so one message. The cause
  is a `detail` check, shown under the unit in Studio OS.

### Symptom first, and four admitted causes

A notification names what a user suffers, not the state of a component. Four
families of causes remain alerts because they give a head start the symptom
does not, with a known gesture.

1. **Saturation**: disk, memory. The symptom arrives too late and breaks
   everything at once.
2. **Deadline**: a certificate, a refused credential refresh, an export or a
   snapshot grown too old.
3. **Blindness**: a silent prober, failed discovery, missing series. Without
   these, the absence of an alert means nothing.
4. **A named culprit nobody owns**: a container in a restart loop, a failed
   Job, a lost scrape target, a secret that does not sync. These are rules of
   the host level, in `warning`.

### Four layers, each seeing what the others cannot

| Layer | Sees | Cannot see | Cadence |
| --- | --- | --- | --- |
| External monitor (Better Stack) | the estate from the internet: public DNS, Cloudflare, the tunnel, Traefik, the application; a dead machine; a dead alert chain | the cause; private hosts | 3 min |
| Checks (studio-prober) | each unit through its Service: does it answer, does it do its work | public routes, since it crosses neither Traefik nor DNS nor a certificate | 60 s |
| Rules (Grafana) | what a label names (a pod, a certificate, a volume), a trend, a ratio over real traffic, log lines | what needs calling the unit; its own death | 1 to 5 min |
| CI and specs (Check, Verify, the daily Watch) | what is true only at a change or from the runner: the right commit deployed, routes holding their contract, file modes | what breaks between two runs | per push, daily |

```mermaid
flowchart TB
  subgraph OUT["Outside the machine"]
    BS["Better Stack<br/>5 monitors, 2 heartbeats"]
    GH["GitHub Actions<br/>Check, Verify, Watch"]
    SL["Slack<br/>#alerts-critical, #alerts-warning"]
    ME(("Founder"))
  end

  subgraph MAC["Mac, VM, k3s"]
    U["Units<br/>health.checks"]
    PR["studio-prober"]
    HZ["health<br/>/healthz"]
    VM[("VictoriaMetrics<br/>VictoriaLogs")]
    GR["Grafana rules"]
    RL["studio-alerts<br/>relay"]
    OS["Studio OS"]
  end

  PR -->|"dials each Service"| U
  HZ -->|GET| PR
  PR -->|"studio_check_*"| VM
  VM --> GR
  VM --> OS
  GR -->|webhook| RL
  RL -->|"one message per incident"| SL

  BS -->|"GET /healthz and the public sites"| HZ
  BS -->|"its own Slack app"| SL
  GH -->|"specs from two vantages"| U
  RL -.->|"Alerting"| BS
  GH -.->|"Infrastructure"| BS
  SL --> ME
  BS -->|email| ME
```

Solid lines detect; dotted lines are proofs of life. Everything inside the
lower frame can die at once, and the two boxes above it are what says so.

A fact has one home. To place a new one, take the first question that answers
yes ([Add an alert](../guides/add-an-alert.md) walks through it):

1. It is observable only from outside the machine: the external monitor.
2. It is true only at a change, or from the runner: CI and specs.
3. It reads "my unit keeps its promise" and is verified by calling the unit
   or reading its metric: a check, declared by the unit.
4. Only a label names its culprit, or it is a trend, a ratio or a count of
   lines: a rule, in the folder of the unit that owns the data, `host/` when
   none does.

The same fact in two layers is admitted only when the two vantages are
independent, as a certificate seen by cert-manager and the certificate served
to Watch. Two readings of one metric are a duplicate, and one goes.

### Severity and routing

`level` decides whether a check notifies; `severity` decides where
([ADR-044](../decisions/044-only-actionable-service-failures-notify.md)).

| Value | Meaning | Channel | Counts in `/healthz` |
| --- | --- | --- | --- |
| `critical` | outside harm now, or irreversible within hours | `#alerts-critical`, one mention | yes, for a `service` check |
| `warning` | drift, an internal tool, staging | `#alerts-warning` | no |
| a `detail` check | diagnosis | Studio OS, never sent | no |

Staging and internal tools always warn. Notifications leave at every hour:
there are no quiet hours and no handling of presence, by the founder's
decision of 2026-12-16.

| Sender | Road | Depends on |
| --- | --- | --- |
| Rules and service checks | Grafana, webhook, `studio-alerts`, Slack Web API | the machine, Grafana, the relay, cluster DNS, Slack |
| External monitors and missed heartbeats | Better Stack's own Slack app, and email | the internet; neither the machine nor the relay |
| A failed workflow on `main`, a failed Watch | Warn posts directly to `#alerts-warning` | GitHub, Infisical and Slack |

On 16 December 2026 the studio chose to keep CI warnings independent of
the cluster. The **Studio** Slack app provides the relay's bot token and
the CI incoming webhook for `#alerts-warning`. Warn uses GitHub OIDC to fetch `ALERTS_WARNING_WEBHOOK_URL`
from `studio-ci` in Infisical. It sends `CI · <repo> · <workflow>` and a link to the failed run
to Slack, even when Grafana or the relay is down. All callers share one
rotation point. A cancelled run or one that never starts sends nothing.

### One message per incident

Grafana groups by folder and rule name and posts to the relay,
`studio-alerts`, an application of its own repository. Grafana's Slack
integration cannot edit a message, so the relay owns the Slack side: one
message per incident, edited as it fires again, turned green when it resolves,
with a reply in its thread. It keeps no state: each message carries metadata
naming its incident, and the relay finds it again in the channel history.

The relay answers Grafana only once delivery completes. A refused batch comes
back at Grafana's next group interval, resolutions included. An incident that
clears before the next attempt can vanish. There is no durable delivery
guarantee, and a rejected request alone does not prove a lost message.

### How long until a message arrives

The delay written on a rule is not the delay of reception. For a service
check the sum is:

```text
prober cycle (up to 60 s)  +  the check's `for` (5m by default)
  +  scrape of the prober (up to one interval)
  +  rule evaluation (up to 1m)  +  Grafana's group wait (30 s)
```

The prober applies each check's `for` itself and raises `studio_check_firing`
only afterwards. That is why one generic rule, `studio-check-failing`, serves
every check of every unit with `for: 0s`. A rule of `telemetry/alerts/` adds
its own `for` to its evaluation interval instead.

### Three states nobody should confuse

| State | Means | Reaches Slack as |
| --- | --- | --- |
| Alerting | the threshold is crossed | the rule's own message |
| NoData | the series the rule reads is missing | `DatasourceNoData`, per rule |
| Error | the query itself failed | `DatasourceError` |

Every rule sets `execErrState: Error` and chooses its empty state on purpose.
`NoData` is for a measurement that should exist (a gauge, a timestamp). `OK`
is for a counter that exists only after a failure, and then something else
must watch its producer.

### Who watches the chain

Nothing on the machine can announce the machine's death, and an alert about
the relay cannot travel through the relay. Better Stack can email the
founder even when Slack is down.

- **Five public monitors.** Studio health expects HTTP 200 and `"status":"ok"`
  from [the public verdict](health.md#the-public-verdict). Signews API,
  Signews web, Portfolio and Public site cover the other URLs. The retiring
  `signews-next.jterrazz.com` still serves the App Store build without a monitor.
- **Alerting** expects a ping every five minutes with fifteen minutes of
  grace. A recent prober cycle, a fresh Grafana evaluation, no recent
  delivery failure and successful Slack identity and channel reads allow
  the relay to ping. A ping proves reads only.
- **Infrastructure** expects a ping every 24 hours with two hours of grace.
  Watch renews it after both checks pass on schedule or during an
  explicit heartbeat test on `main`.

Check [rollout status](../guides/connect-alert-monitors.md#rollout-status)
for the difference between configured deadlines and active senders.

## What was rejected

- **A critical level for internal tools.** It made 51 sources of
  interruption; the rework aimed at 16. The founder notices a broken Kaneo by
  opening Kaneo.
- **Quiet hours and presence handling.** Proposed so that nothing wakes the
  founder at night; he chose notifications at every hour, with nothing to
  maintain.
- **A weekly automatic drill.** A Monday test message was designed to prove
  the road end to end. The founder declined it; the heartbeat and a rehearsal
  before each routing change carry that proof.
- **A relay that acknowledges first and delivers from memory.** The design
  answered 202 and retried from a queue in RAM. The counter-review measured
  that Grafana does send a refused batch again at the next group interval,
  and that an acknowledged queue loses its work on a crash, can invert an
  opening and its resolution, and hides saturation from Grafana. The relay
  stays synchronous.
- **Alert texts carried as labels of the check.** Joining a title and a
  summary onto the series made two alerts when a text changed and none when
  the text was missing. The identity stays namespace, unit, environment and
  check; long text lives in the unit's README.
- **A counter in the site's analytics client.** The SDK resolves its promise
  the same way on a 202, a 401 and a 503, so the counter would have counted
  refusals as successes. `openpanel-events-missing` compares site traffic
  with events actually stored instead.
- **A fast and a slow burn-rate pair.** Traffic is too uneven for two
  windows to mean anything; one threshold per journey, with a floor on
  volume ([Objectives](../reference/slo.md)).
- **A second Grafana contact that posts to Slack.** The same DNS failure
  interrupted both delivery paths. The external monitor can email the founder.

## What can go wrong

- **The machine stops.** Nothing inside reports it. Seen on 2026-12-15; the
  external monitor is the only witness.
- **Cluster DNS fails.** From 2026-11-24 to 2026-12-15 the upstream resolver
  refused the cluster's queries and roughly one notification in three never
  reached Slack, on both roads
  ([ADR-040](../decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)).
- **A broken query looks like an outage.** One rule in error produced 48
  alert instances, one per container, on 2026-12-15. Hence the `Error` state.
- **Missing data reads as a number.** A rule once announced an export 30
  hours old while its series held no point. Hence the explicit empty state.
- **An untested alert is a hypothesis.** An inverted comparison and a wrong
  JSON index each raised a false critical alert on the day of the cutover.
  `make check-alerts` replays metric thresholds. CI exercises the log
  rules with `make test`.
- **The prober restarts.** It forgets which critical checks it has seen, and
  confirmation starts again; verify coverage after each release.
- **A heartbeat proves less than it seems.** It shows the chain can read
  Slack, not that a message was written.
- **Low traffic hides a total outage** from a request budget: no request is
  unknown, not healthy.

## Where it lives

| What | Where |
| --- | --- |
| A unit's checks | `health.checks` of its `manifest.yaml` |
| A unit's rules, and their cases | its `telemetry/alerts/<group>.yaml`, its `tests/<group>.cases.yaml` |
| The reason and the response of each alert | the `Alerts` section of the unit's README |
| The generic rule and the prober's own | studio-prober's repository |
| Routing | `src/kubernetes/services/telemetry/grafana/upstream/contact-point-slack.yaml` |
| The proof | `make check-alerts` (thresholds, the catalogue), `make test` (two Grafana releases, a local receiver) |
| The decisions | ADR-028, [ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md), ADR-044 |
