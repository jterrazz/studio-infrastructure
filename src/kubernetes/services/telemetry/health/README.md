# health

One public page that answers "is everything all right?", at
`https://health.jterrazz.com/healthz`. A monitor outside the Mac reads it, so someone is
told even when the whole Mac is dead.

## Why it is here

Everything that raises an alert runs on the machine it watches. When the Mac lost power on
15 December 2026, none of it could say so. Better Stack, an external monitor, now asks this
page every three minutes. **No answer is the most important alert there is.**

The answer comes from `studio-prober`, which checks every unit. The prober knows the whole
estate, so it must not be public. This page is a small nginx with no rights, and it can
reach one port of the prober.

## How it works

```text
 Better Stack
     │ every 3 min
 Cloudflare, Traefik
     │
 health
     │ asks again, itself
 studio-prober
```

nginx passes nothing through from the internet. It writes a new request to one fixed
address and copies only the visitor's address, which the prober needs to limit abuse.

## What it answers

| Answer | Means | Look at |
| --- | --- | --- |
| `200`, `ok` | the last check is under 3 minutes old, and no critical service check fails | nothing |
| `503`, `failing` | a critical service check has failed long enough to be sure | that unit |
| `503`, `stale` | there is no fresh result, or a critical check has disappeared | the prober |
| `503`, `stale`, empty `checked_at` | the prober cannot be reached, or has just started | the prober |
| `429` | one address asked more than 10 times in a row | your own script |
| nothing, or a Cloudflare 5xx | the Mac, the virtual machine, the tunnel or this page is down | the Mac first |

The answer holds a `status` and a time, `checked_at`. It never names a unit: the detail is in
Studio OS, on the private network. Other paths answer 404, and other methods 405.

## Its limits

- **It has no state and no secret.** It stays reachable while the estate is failing, because
  its own readiness does not depend on the answer.
- **It has no check of its own.** The prober would be reading its own last answer
  ([ADR-035](../../../../../docs/decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).

## What can go wrong

- **`stale` for under a minute** after the prober restarts. It has not finished its first
  round. If it repeats, it is a real problem.
- **`stale` on a new cluster.** Tools start before applications, so the prober is not there
  yet.
- **`stale` that lasts, with an empty `checked_at`.** This page cannot reach the prober.
  Check that the prober's release admits `health` on its port, that its Service exists and
  that a round has finished. Its release needs version 2.3.1 of the manifest chart, or later.
- **`ok` too early.** A restarted prober has forgotten which critical checks existed. Trust
  the answer once it has found them again.

The founder sets the monitor, **Studio health**, in
[Better Stack](../../../../../docs/reference/outside.md#better-stack).

## Alerts

This page raises none itself. Better Stack sees its failures.

When the answer is not 200:

1. In Studio OS, read the prober's last finished cycle and its critical checks.
2. Fix the cause there.
3. From a network outside the tailnet, confirm a 200 with a recent `checked_at`.
