# Alerting

An alert is a request for action, sent to one person. This page explains what
deserves one, who sends it, and what happens when the machine that sends them
dies.

> **Observe** · [Telemetry](telemetry.md) · [Health](health.md) ·
> **Alerting**

## What deserves a message

One question sorts every fact: what does the founder do on reading it?

| Destination | When | Where |
| --- | --- | --- |
| **`critical`** | someone outside is harmed now, or something irreversible is hours away | `#alerts-critical`, with a mention |
| **`warning`** | a drift, a shrinking margin, an internal tool down. Tomorrow is soon enough | `#alerts-warning` |
| **nothing** | it calls for no gesture | a panel in Grafana |

- **There is no "info" level.** A message that asks for nothing teaches its
  reader to ignore the channel.
- **A tool only the founder and agents use is never critical.** They notice by
  using it.
- **Staging is never critical.**
- **Messages leave at any hour.** No quiet hours, nothing to maintain.

Before the redesign of 16 December 2026, 44 checks out of 69 were critical, and
the word sorted nothing
([ADR-044](../decisions/044-only-actionable-service-failures-notify.md)).

## Symptoms first, and four causes

An alert names what a user suffers. Four causes are admitted because waiting
for the symptom would be too late:

1. **Saturation**: a disk or memory filling.
2. **A deadline**: a certificate, a refused login, a backup grown old.
3. **Blindness**: a silent prober, a missing series.
4. **A culprit nobody owns**: a container restarting in a loop, a failed job.

## Four layers

No layer sees everything, so each fact goes to the one that can.

| Layer | Sees | Cannot see |
| --- | --- | --- |
| **External monitor** (Better Stack), every 3 min | the public sites as a visitor, a dead machine | the cause, anything private |
| **Checks** (studio-prober), every minute | whether each unit does its job | DNS, certificates, the tunnel |
| **Rules** (Grafana) | trends, ratios, log lines, one culprit among many | its own death |
| **CI**, on each change and every morning | routes, privacy and permissions, as deployed | what breaks in between |

One fact in two layers is a duplicate, unless each sees it from its own side.

## The road of a message

```mermaid
flowchart LR
  subgraph machine["The machine"]
    rules["Grafana<br/>rules and checks"] --> relay["studio-alerts"]
  end
  relay --> slack["Slack"]
  ci["A failed workflow"] --> slack

  monitor["Better Stack"] --> slack
  monitor --> email["Email"]
  relay -. "Alerting: alive, every 5 min" .-> monitor
  ci2["Watch"] -. "Infrastructure: verified, every day" .-> monitor
```

**One incident, one message.** The relay edits it as things change, turns it
green at the end and replies in its thread. Grafana cannot edit a Slack message,
which is why the relay exists
([ADR-028](../decisions/028-an-alert-is-one-slack-message-that-resolves-in-place.md)).

**The road itself is watched from outside.** Two heartbeats expect a sign of
life. If the alert chain or the daily tests go quiet, Better Stack writes, by
email too. That needs neither the machine nor Slack.

**A message takes about seven minutes** for a check: one cycle of the prober,
its five minutes of confirmation, then up to two more for Grafana to read it
and group it.

## Missing is not zero

A rule states what an absent series means. If the measure should exist, its
absence is an alert. If it is a counter born with the first failure, absence is
fine, and something else watches its producer. A query that fails is reported
as such. One broken query once produced 48 false outages in a minute.

## What was rejected

- **Retrying from memory in the relay.** Grafana already sends a refused batch
  again; a queue in memory loses its work in a crash.
- **A second direct road from Grafana to Slack.** The same DNS failure cut
  both.
- **Two speeds of error-budget alerts.** Traffic here is too uneven
  ([Objectives](../reference/slo.md)).

## What can go wrong

- **An untested alert is a hypothesis.** An inverted comparison once raised a
  false critical. `make check-alerts` replays every metric rule on invented
  data.
- **A message can be lost.** If Slack refuses it and the alert clears before
  Grafana's next attempt, nobody is told. Delivery is retried, never guaranteed.
- **A living heartbeat proves less than it seems.** It shows the relay can
  read Slack, not that a message was written.
- **Little traffic hides an outage.** With no request, there is no error
  ratio. That is unknown, not healthy.

An alert just arrived: [Respond to an alert](../guides/respond-to-an-alert.md).
To add one: [Add an alert](../guides/add-an-alert.md).
