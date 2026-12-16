# Connect alert monitors

How the founder sets up what watches the estate from outside the machine: six
monitors, two heartbeats, and a webhook for failed workflows. These settings
live in Better Stack, Slack, Infisical and GitHub, where no pull request can put them.

> **For:** the founder; nobody else holds these accounts.
> **Before:** [Alerting](../concepts/alerting.md#who-watches-the-chain).
> **Next:** [Respond to an alert](respond-to-an-alert.md).

## When to use this

Once, to activate the external layer, and again whenever a public host or a
heartbeat changes. The cluster's own rules run without it, but until each
item below is configured and tested, a stopped machine tells nobody.

In Better Stack select the studio team and verify capacity for six monitors
and two heartbeats. Keep every day and hour active. Leave maintenance windows
empty: notifications leave at every hour.

## Rollout status

Verified on 2026-12-16. The service checks and relay changes landed in
[studio-prober #11](https://github.com/jterrazz/studio-prober/pull/11)
and [studio-alerts #17](https://github.com/jterrazz/studio-alerts/pull/17).
The application changes also landed in [signews-api #39](https://github.com/jterrazz/signews-api/pull/39),
[signews-web #22](https://github.com/jterrazz/signews-web/pull/22),
[jterrazz-web #25](https://github.com/jterrazz/jterrazz-web/pull/25)
and [studio-os #10](https://github.com/jterrazz/studio-os/pull/10).

The following changes remain open. A merged caller alone cannot prove
delivery. Set the destinations below before enabling the senders.

| Change | Needs |
| --- | --- |
| [Relay #18](https://github.com/jterrazz/studio-alerts/pull/18) | `HEARTBEAT_URL` and the fresh delivery signal |
| [Infrastructure #88](https://github.com/jterrazz/studio-infrastructure/pull/88) | the relay and `WATCH_HEARTBEAT_URL` |
| [Infrastructure #91](https://github.com/jterrazz/studio-infrastructure/pull/91) | independent tests and 48 continuous hours of receipts |

## 1. Set delivery first

1. Confirm the founder's address and email notifications in incident
   settings. Select the founder as responder. If using an escalation policy,
   put email in its first step with zero delay.
2. Connect the studio workspace through the [Slack integration](https://betterstack.com/docs/uptime/slack/).
   Authorize the app, invite it to `#alerts-critical` and select that channel
   for incident openings and recoveries. Include all six monitors and both
   heartbeats. Keep email enabled even when Slack is connected: email does
   not depend on the Slack workspace.
3. In Slack create a dedicated incoming webhook for `#alerts-warning`.
   Save it once in Infisical, project `studio-ci`, environment `prod`,
   path `/`, key `ALERTS_WARNING_WEBHOOK_URL`. Each warning job reads it
   through GitHub OIDC. Keep it out of repository secrets. Keep the
   existing Grafana webhook in place during the observation period.
4. To check a rotation, dispatch **Warn** on `main` in studio-actions
   with the test box checked. Expect one message marked `[TEST]` and
   HTTP 200 with `ok`, as in the
   [delivery test](https://github.com/jterrazz/studio-actions/actions/runs/49907370312).
   Record the run link only.

## 2. Create six monitors

In [Monitors](https://betterstack.com/docs/uptime/uptime-monitor/), choose
**Create monitor** once per row. Use GET every three minutes, validate TLS,
disable redirects and select HTTP status 200. For the first row select a
keyword monitor that also requires the literal text shown. Use immediate
confirmation and recovery. Select the destinations above and save each one.

| Name | URL | Required body |
| --- | --- | --- |
| Studio health | `https://health.jterrazz.com/healthz` | `"status":"ok"` |
| Signews API | `https://signews.jterrazz.com/api/ready` | Any |
| Signews mobile | `https://signews-next.jterrazz.com/api/ready` | Any |
| Signews web | `https://sig.news/` | Any |
| Portfolio | `https://www.jterrazz.com/` | Any |
| Public site | `https://spwn.sh/` | Any |

Wait for a green check on each URL. An unexpected redirect needs
investigation. Leave the mobile monitor active while installed clients use
that address: the App Store build still calls it.

The first monitor is the one that reports a dead machine: any answer but a
200 is an alert, a timeout included
([Health](../concepts/health.md#the-public-verdict)).

## 3. Create two heartbeats

1. In [Heartbeats](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor/)
   choose **Create heartbeat**. Name it **Alert chain**, set **Expect a
   heartbeat every** to five minutes and grace to fifteen minutes. Enable
   email and Slack, then save. The deadline is twenty minutes after a ping.
2. Store its private URL directly in Infisical, project `studio-infrastructure`,
   environment `prod`, folder `/applications/studio-alerts`, key `HEARTBEAT_URL`.
   Create it **before** the relay rollout. Never paste either URL into a pull
   request, a chat, a log or shell history.
3. Repeat for **Watch** with period 24 hours and grace two hours. Put that URL
   in the infrastructure repository's Actions secret `WATCH_HEARTBEAT_URL`.
   Only a green scheduled run renews it. The daily schedule is 07:17 UTC.
4. After the lead rolls out the relay, restart Grafana through the controlled
   release procedure to refresh the mounted policy. Confirm first receipt for
   each heartbeat in Better Stack. Never seed a healthy status by hand.

Check the effective notification policy in Grafana after restart. On
2026-12-16 the live relay contact addressed `studio-alerts-prod`, but the
direct Slack route still matched `namespace=studio-alerts`. The file on
main already says `studio-alerts-prod`. Until the running matcher agrees,
a relay outage can also silence its own alert.

## Prove it

Use an authorized rehearsal and independent email. Confirm an opening, an
update, a resolution and its thread in both Slack channels. Then exercise one
fault at a time:

- a stopped relay;
- DNS loss in the cluster;
- a Slack refusal;
- unavailable metrics;
- a missing watchdog.

For each fault, verify that pings stop, an incident arrives by email and
recovery follows a genuine fresh ping. Check the scheduled Watch deadline
independently. Record times and outcomes only.

## Then retire the direct route

The direct route is intended to send alerts about the relay to Slack.
That route shares cluster DNS and Slack with what it backs up, so it goes,
but only on evidence (pull request #91).

1. Record at least 48 continuous healthy hours with both witnesses active.
   Restart the observation period after any unexplained gap.
2. Keep the direct route if a test or a receipt is missing.
3. Remove its unused contact only after the new routing tree is loaded.
4. Revoke its webhook last. The separate CI webhook stays.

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
