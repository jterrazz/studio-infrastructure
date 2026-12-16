# health

The public verdict of the estate: `https://health.jterrazz.com/healthz`. One nginx
that relays a single GET to the prober and returns its answer. It is for the external
monitor (Better Stack), which is the only thing able to say that the machine itself is
gone.

## Why it is here

Everything that watches the estate runs on the one machine it watches: the prober,
Grafana, the relay. When the Mac lost power on 2026-12-15, none of them could say so.
A monitor outside the machine pulls this URL every few minutes; no answer is the most
important alert there is, and it travels by a road that shares nothing with the cluster
([ADR-035](../../../../../docs/decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md),
[ADR-044](../../../../../docs/decisions/044-only-actionable-service-failures-notify.md)).

The verdict is computed by `studio-prober`, an application. This unit exists because an
application's namespace must not hold a public route to its internals: the relay is the
one public door, and the prober grants it one port.

## How it works

```mermaid
sequenceDiagram
  participant M as External monitor
  participant C as Cloudflare tunnel
  participant H as health (nginx)
  participant P as studio-prober :8081

  M->>C: GET health.jterrazz.com/healthz
  C->>H: Traefik, tunnel entrypoint
  H->>P: fresh GET /healthz, client IP only
  P-->>H: 200 ok, or 503 failing or stale
  H-->>M: same status, Cache-Control no-store
```

| Answer | Means |
| --- | --- |
| `200`, `"status":"ok"` | the last cycle is under 3 minutes old and no critical service check is firing |
| `503`, `"status":"failing"` | a critical service check has failed for its whole confirmation period |
| `503`, `"status":"stale"` | the prober finished no cycle in 3 minutes, just started, or is unreachable (`checked_at` null) |
| `429` | more than 10 requests in a row from one address |
| nothing, or a Cloudflare 5xx | the Mac, the VM, the tunnel or this relay is down |

The body carries `status` and `checked_at` and never a unit, a check or a reason. Every
other path of the host answers 404, every other method 405.

## Boundaries

- nginx builds a new request to one fixed URI. It forwards no header and no body from
  the internet but the edge's client address, which the prober uses for its rate limit.
- It reaches the prober's verdict port, 8081, and nothing else; the prober's metrics
  port is not reachable from here.
- It holds no state and no secret. Its own readiness is TCP, independent of the verdict,
  so a failing estate never takes the relay off its route.
- The route is not probed by our own smoke test (`smoke: false`): probing the verdict
  would feed the previous cycle into the next.

## What was rejected

- **`status.jterrazz.com`.** That name is already a CNAME to the founder's Better Stack
  status page, created by hand, and external-dns never overwrites a record it does not
  own. The verdict took `health.jterrazz.com`, and the status page can display it.
- **A public route on the prober itself.** It would put an application that lists every
  Record behind a public hostname. A relay with no rights costs 16Mi.
- **A push heartbeat alone.** A pull from outside already is the dead man's switch for
  the machine; the heartbeats added later witness the alert chain, a different fact
  ([Alerting](../../../../../docs/concepts/alerting.md)).
- **Unit names in the body.** A public page that lists what is down is a map for an
  attacker. The detail is in Studio OS, on the tailnet.

## What can go wrong

- **A persistent 503 with a null timestamp** is the relay failing to reach the prober:
  check that the prober's release grants `health` its port, its Service, and that a
  cycle completed. The application must use manifest chart 2.3.1 or later for the grant.
- **A fresh cluster** starts services before applications, so the relay answers `stale`
  until the prober is deployed; nginx resolves the name at request time for that reason.
- **A prober restart** answers `stale` during its first cycle, under a minute. The
  monitor should confirm two failures before alerting.
- **A restart also forgets** which critical identities the prober had learned; the
  verdict is uncertain until discovery completes.

## Not in code

- The monitor is configured by the founder outside this repository:
  [Connect alert monitors](../../../../../docs/guides/connect-alert-monitors.md).
- The rule for the monitor is "alert when the status is not 200". Do not require a
  response time: the answer is computed in memory.
- Only critical service checks decide the verdict. Internal tools and staging never
  turn it red.

## Alerts

This unit declares no check and owns no rule, on purpose: a check of the verdict through
its own route would be circular. Its failure is seen from outside, by the monitor.
On a non-200, read the prober's last completed cycle and its critical checks in Studio
OS, then confirm a 200 with a current `checked_at` from a network outside the tailnet.
