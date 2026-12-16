# Alerting

A public outage must reach the founder even when the machine is off.
Better Stack requests the public journeys and the [health verdict](health.md).
Grafana explains what failed inside the cluster. Both paths operate at every
hour. Neither waits for someone to be online.

## Which failures notify

| Signal | Destination | Why |
| --- | --- | --- |
| Public monitor or missed heartbeat | Better Stack email and Slack | The cluster or Slack can fail |
| Critical service or imminent irreversible loss | `#alerts-critical`, first post mentions `@here` | Someone must act now |
| Internal tool, staging or degradation | `#alerts-warning` | Investigate promptly |
| Failed main workflow | Independent incoming webhook in `#alerts-warning` | The failed run contains the evidence |
| Detail check | Studio OS and metrics | It explains a symptom |

The prober confirms each failure for the declared time. Its generic rule
forwards service checks. Only critical services decide the public verdict.
Production pipeline freshness counts because delay can cost a publication.
A successful pipeline still needs a public result. A missing critical
identity seen since startup or stale discovery makes the verdict uncertain.
A restart loses that memory and starts confirmation again.

The [objectives](../reference/slo.md) measure server responses under real
traffic. A missing counter, a failed request and a silent machine are three
different observations. Never infer availability from an empty graph.

## How delivery works

Grafana groups ordinary alerts by folder and title. The first group waits
zero seconds. Updates can wait one minute. Critical alerts repeat every four
hours and warnings every day. Evaluation errors take precedence over the
heartbeat and group by datasource. Missing data groups by rule. A sparse
event counter can be healthy when absent if another check watches its source.

The relay edits one Slack message per incident and replies on resolution.
It acknowledges a batch once delivery completes. A later batch can repeat
work after a timeout. An incident that clears before the next attempt can
disappear. A rejected request alone cannot establish that a message was lost.

## How to tell when monitoring stops

The alert chain renews every five minutes. It depends on a recent prober
cycle, no recent delivery failure, a fresh Grafana evaluation, the relay and
Slack identity and channel reads. It cannot prove a write. Watch renews a
second heartbeat after both scheduled jobs succeed. Email remains independent
of the Slack workspace. The [founder guide](../guides/connect-alert-monitors.md)
covers the fault tests and observation period before retiring the fallback.

See [the index](../reference/alerts.md) and [incident response](../guides/respond-to-an-alert.md).
