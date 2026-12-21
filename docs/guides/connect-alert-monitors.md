# Connect alert monitors

How to set up, and test, the watchers that live outside the machine: Better Stack, its
two heartbeats, and the two roads to Slack. Only the founder holds these accounts.

> Before: [Alerting](../concepts/alerting.md#the-road-of-a-message). Next:
> [Respond to an alert](respond-to-an-alert.md).

Come back here when a public host, a heartbeat or a Slack credential changes.

## What is connected

| Watcher | Sees | Writes to |
| --- | --- | --- |
| Five Better Stack monitors | the public sites and the public verdict | `#alerts-critical`, email |
| Two Better Stack heartbeats | the alert chain, the daily tests | `#alerts-critical`, email |
| The **Studio** Slack app, its bot | every alert, sent by `studio-alerts` | both channels |
| The **Studio** Slack app, its webhook | a failed workflow, sent by CI | `#alerts-warning` |

## 1. Prepare the destinations

1. **Email.** In Better Stack, select the founder as the responder and enable email, at
   the first step and without delay. Email is what still works when Slack does not.
2. **Slack, for Better Stack.** Connect the workspace with the
   [integration](https://betterstack.com/docs/uptime/slack/), invite the app to
   `#alerts-critical`, and send it openings and recoveries of every monitor and heartbeat.
3. **Slack, for CI.** In the **Studio** app, keep one incoming webhook, for
   `#alerts-warning`. Store it in Infisical: project `studio-ci`, `prod`, `/`, key
   `ALERTS_WARNING_WEBHOOK_URL`.

To test the CI webhook, run the **Warn** workflow of studio-actions on `main` with its
test box checked. One message marked `[TEST]` must arrive.

Keep every hour active, and no maintenance window.

## 2. Create the five monitors

In [Monitors](https://betterstack.com/docs/uptime/uptime-monitor/): `GET` every three
minutes, expect 200, validate TLS, follow no redirect, confirm at once.

| Name | URL | Body must contain |
| --- | --- | --- |
| Studio health | `https://health.jterrazz.com/healthz` | `"status":"ok"` |
| Signews API | `https://signews.jterrazz.com/api/ready` | |
| Signews web | `https://sig.news/` | |
| Portfolio | `https://www.jterrazz.com/` | |
| Public site | `https://spwn.sh/` | |

`signews-next.jterrazz.com` has no monitor on purpose: it serves an App Store build that
is being replaced.

## 3. Create the two heartbeats

In [Heartbeats](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor/), with
email and Slack enabled:

| Name | Expects a sign | Grace | Its address goes to |
| --- | --- | --- | --- |
| **Alerting** | every 5 minutes | 15 minutes | Infisical, `studio-infrastructure`, `prod`, `/applications/studio-alerts`, key `HEARTBEAT_URL`. Then restart `studio-alerts` |
| **Infrastructure** | every 24 hours | 2 hours | this repository's Actions secret `WATCH_HEARTBEAT_URL` |

A heartbeat's address is a secret: whoever has it can fake a sign of life. Never put it in
a chat, a pull request or a log.

Then check that each receives a real sign:

- **Alerting**: the relay's log says `Alerting heartbeat` with `accepted` true.
- **Infrastructure**: run **Watch** on `main` with `renew_heartbeat` enabled, and check
  that **Renew Infrastructure** passed. This hides a missed schedule, so also check the
  next scheduled run.

## 4. Check that Grafana has one road

Every contact point and route in Grafana must call the relay, on port 8080. In the Slack
app, **Incoming Webhooks** must hold one entry, CI's. A second one would be a road nobody
watches.

## Prove it

Send one test alert of each severity: each must arrive once, in its channel, and turn green
with a reply in its thread.

Then, in an authorised rehearsal, break one thing at a time: stop the relay, cut the
cluster's DNS, revoke Slack, stop the metrics, remove the watchdog. Each time, the
**Alerting** signs must stop, an email must arrive, and recovery must follow a real sign.
Record times and results, never an address.

## If it goes wrong

| Symptom | Cause and gesture |
| --- | --- |
| A monitor is red on a redirect | the host answers 301 or 308. Compare the URL with the unit's route before you loosen the monitor |
| Studio health blinks during a prober release | the prober has no result during its first minute. If it repeats, it is a real problem |
| A new heartbeat never arrives | the relay started before its secret existed: restart it. Or Grafana still has the old policy: step 4 |
| Email arrives, Slack does not | the app is not in the channel, or that monitor is not in the integration |
