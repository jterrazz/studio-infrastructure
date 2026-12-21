# health

The estate's public answer to "is everything all right?", at
`https://health.jterrazz.com/healthz`. A monitor outside the machine reads it, so
someone is told even when the whole machine is dead.

It is one small nginx. It passes the question to the prober and returns the answer.

## Why it is here

The prober, Grafana and the relay all run on the machine they watch. When the Mac lost
power on 15 December 2026, none of them could say so. An external monitor (Better Stack)
now asks this address every few minutes. No answer is the most important alert there is
([ADR-035](../../../../../docs/decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md),
[ADR-044](../../../../../docs/decisions/044-only-actionable-service-failures-notify.md)).

The verdict comes from `studio-prober`, an application that knows every unit. That
application must not be public. This relay is, and it can reach only one of its ports.

## How it works

```mermaid
sequenceDiagram
  participant M as External monitor
  participant C as Cloudflare tunnel
  participant H as health (nginx)
  participant P as studio-prober

  M->>C: GET health.jterrazz.com/healthz
  C->>H: through Traefik
  H->>P: a new GET /healthz, port 8081
  P-->>H: 200 ok, or 503 failing or stale
  H-->>M: the same status, never cached
```

| Answer | Means |
| --- | --- |
| `200`, `"status":"ok"` | the last cycle is under 3 minutes old and no critical service check is failing |
| `503`, `"status":"failing"` | a critical service check has failed for its whole confirmation period |
| `503`, `"status":"stale"` | there is no fresh result, or a known critical check has disappeared |
| `429` | more than 10 requests in a row from one address |
| nothing, or a Cloudflare 5xx | the Mac, the VM, the tunnel or this relay is down |

The answer holds `status` and `checked_at`, never the name of a unit. `checked_at` is
null while the prober cannot be reached, or before its first cycle ends. Any other path
answers 404, any other method 405.

What counts in the verdict is explained in
[Health](../../../../../docs/concepts/health.md#the-public-verdict).

## Boundaries

- **Nothing from the internet passes through.** nginx builds a new request to one fixed
  address. It copies only the visitor's address, which the prober needs for its rate
  limit.
- **It reaches one port of the prober**, 8081. The metrics port is closed to it.
- **It holds no state and no secret.** Its readiness does not depend on the verdict, so a
  failing estate never removes the relay from its route.
- **Our own tests skip this route** (`smoke: false`). Testing the verdict would feed the
  last cycle into the next.

## What was rejected

- **A public route on the prober.** It would expose an application that lists every unit.
  A relay with no rights costs 16Mi.
- **A heartbeat alone.** Being asked from outside already proves that the machine is
  alive. The two heartbeats watch something else: the alert chain and the daily tests
  ([Alerting](../../../../../docs/concepts/alerting.md)).
- **Unit names in the answer.** A public list of what is down would help an attacker. The
  detail is in Studio OS, on the tailnet.
- **The name `status.jterrazz.com`.** The old status page is
  [outside the platform](../../../../../docs/reference/outside.md#slack-and-better-stack).

## What can go wrong

- **A 503 that lasts, with a null `checked_at`.** The relay does not reach the prober.
  Check that the prober's release admits `health` on its port, that its Service exists and
  that a cycle has finished. That release needs version 2.3.1 of the manifest chart, or
  later.
- **A new cluster answers `stale` at first.** Services start before applications, so the
  prober is not there yet.
- **A restart of the prober answers `stale` for under a minute**, until its first cycle
  ends. If **Studio health** reports a short failure, look at the next cycle.
- **A restart also makes the prober forget** which critical checks it knew. The verdict is
  uncertain until it has found them again.

## Not in code

- **The monitor is set in Better Stack by the founder**
  ([Connect alert monitors](../../../../../docs/guides/connect-alert-monitors.md)). It is
  called **Studio health**, and expects a 200 with `"status":"ok"`.

## Alerts

This unit has no check and no rule, on purpose: a verdict that checks itself would go in
circles. The external monitor sees its failures.

When the answer is not 200:

1. In Studio OS, read the prober's last finished cycle and its critical checks.
2. Fix the cause there.
3. From a network outside the tailnet, confirm a 200 with a recent `checked_at`.
