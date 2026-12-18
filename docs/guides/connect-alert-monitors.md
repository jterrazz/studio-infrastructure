# Connect alert monitors

Use Better Stack to detect outages from outside the machine. GitHub sends
workflow failures to Slack through a separate webhook.

> **For:** the founder; nobody else holds these accounts.
> **Before:** [Alerting](../concepts/alerting.md#who-watches-the-chain).
> **Next:** [Respond to an alert](respond-to-an-alert.md).

## When to use this

Check delivery at rollout and whenever a public host or a heartbeat changes.
The cluster cannot report its own outage.

The founder created five monitors and two heartbeats in the studio team
on 2026-12-16. Keep all hours active and maintenance windows empty.

## Rollout status

The **Studio** Slack app has two jobs. The relay uses its bot token in
`#alerts-critical` and `#alerts-warning`. CI uses its incoming webhook in
`#alerts-warning`. Grafana only calls the relay.

Watch renews **Infrastructure** after both checks pass. Grafana sends the
**Alerting** watchdog to the relay every five minutes. The relay checks
Slack identity and reads both channels before it calls Better Stack.

## 1. Set delivery first

1. Confirm the founder's address and email notifications in incident
   settings. Select the founder as responder. If using an escalation policy,
   put email in its first step with zero delay.
2. Connect the studio workspace through the [Slack integration](https://betterstack.com/docs/uptime/slack/).
   Authorize the app, invite it to `#alerts-critical` and select that channel
   for incident openings and recoveries. Include all five monitors and both
   heartbeats. Keep email enabled even when Slack is connected: email does
   not depend on the Slack workspace.
3. In Slack use a dedicated incoming webhook for `#alerts-warning` on
   the **Studio** app.
   Save it once in Infisical, project `studio-ci`, environment `prod`,
   path `/`, key `ALERTS_WARNING_WEBHOOK_URL`. Each warning job reads it
   through GitHub OIDC. Keep it out of repository secrets. The message starts with
   `CI · <repo> · <workflow>` and links to the failed run.
4. To check a rotation, dispatch **Warn** on `main` in studio-actions
   with the test box checked. Expect one message marked `[TEST]` and
   HTTP 200 with `ok`, as in the
   [delivery test](https://github.com/jterrazz/studio-actions/actions/runs/49907370312).
   Record the run link only.

## 2. Verify five monitors

In [Monitors](https://betterstack.com/docs/uptime/uptime-monitor/), choose
**Create monitor** for any missing row. Use GET every three minutes, validate TLS,
disable redirects and select HTTP status 200. For the first row select a
keyword monitor that also requires the literal text shown. Use immediate
confirmation and recovery. Select the destinations above and save each one.

| Name | URL | Required body |
| --- | --- | --- |
| Studio health | `https://health.jterrazz.com/healthz` | `"status":"ok"` |
| Signews API | `https://signews.jterrazz.com/api/ready` | Any |
| Signews web | `https://sig.news/` | Any |
| Portfolio | `https://www.jterrazz.com/` | Any |
| Public site | `https://spwn.sh/` | Any |

Verify HTTP 200 on each URL. An unexpected redirect needs
investigation. Leave `signews-next.jterrazz.com` without a monitor. This
legacy API host serves the current App Store build until its replacement.

Studio health reports a timeout, an unexpected status or a missing keyword
([Health](../concepts/health.md#the-public-verdict)).

## 3. Verify two heartbeats

1. In [Heartbeats](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor/)
   open **Alerting** for the alert chain. Set **Expect a
   heartbeat every** to five minutes and grace to fifteen minutes. Enable
   email and Slack, then save. The deadline is twenty minutes after a ping.
2. Store its private URL directly in Infisical, project `studio-infrastructure`,
   environment `prod`, folder `/applications/studio-alerts`, key `HEARTBEAT_URL`.
   The relay manifest requires this key. Restart the relay after rotation. Never paste either URL into a pull
   request, a chat, a log or shell history.
3. Open **Infrastructure**. Set a 24-hour period and two hours of grace.
   Store its URL only in the infrastructure repository’s Actions secret
   `WATCH_HEARTBEAT_URL`.
   Watch runs daily at 07:17 UTC. For a live test, dispatch Watch on
   `main` with `renew_heartbeat` enabled. This resets the deadline and
   can mask a missed schedule. Verify scheduled runs separately.
   Confirm that **Renew Infrastructure** passed. It requires HTTP 2xx.
4. Check the relay log for `Alerting heartbeat` with `accepted` true.
   This records HTTP 2xx without the private URL. Confirm both receipts
   in Better Stack. Never seed a healthy status by hand.

## Prove it

Use an authorized rehearsal and independent email. Confirm an opening, an
update, a resolution and its thread in both Slack channels. Then exercise one
fault at a time:

- a stopped relay;
- DNS loss in the cluster;
- a Slack refusal;
- unavailable metrics;
- a missing watchdog.

For each fault, verify that **Alerting** pings stop, an incident arrives by
email and recovery follows a genuine fresh ping. Check **Infrastructure**
independently. Its deadline is 26 hours after the last successful Watch ping.
Record times and outcomes only.

## Check the live policy

Grafana's contact points and every route must use the relay on port 8080.
Test one critical and one warning notification, each with a distinct name.
Check the two channels for a single Studio bot post each. Under **Studio**
in Slack, **Incoming Webhooks** holds one entry, CI's for
`#alerts-warning`. The former Grafana entry for `#alerts-critical` is
revoked: an entry reappearing there is a second road nobody watches.

## If it goes wrong

- **A monitor is red on a redirect.** The host answers 301 or 308 where a 200
  was expected: check the URL against the unit's route before loosening the
  monitor.
- **The health monitor flaps at a prober release.** The prober answers
  `stale` during its first cycle, under a minute, so a three-minute monitor
  rarely sees it. A flap that repeats is a real finding.
- **A heartbeat never arrives after the rollout.** The secret was created
  after the pod started, or Grafana still holds the old policy: see step 3.4.
- **Email arrives, Slack does not.** The app is not in the channel, or the
  monitor is not in the integration's list.
