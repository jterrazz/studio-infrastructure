# Connect alert monitors

The founder owns these settings. In Better Stack select the studio team
and verify capacity for six monitors and two heartbeats. Keep every day and
hour active. Leave maintenance windows empty.

## Set delivery first

1. Confirm the founder's address and email notifications in incident
   settings. Select the founder as responder. If using an escalation policy,
   put email in its first step with zero delay.
2. Connect the studio workspace through the [Slack integration](https://betterstack.com/docs/uptime/slack/).
   Authorize the app, invite it to `#alerts-critical` and select that channel
   for incident openings and recoveries. Include all six monitors and both
   heartbeats. Keep email enabled even when Slack is connected.
3. In Slack create a **separate** incoming webhook for `#alerts-warning`.
   Under GitHub **Settings → Secrets and variables → Actions**, create
   `ALERTS_WARNING_WEBHOOK_URL` in studio-actions, studio-infrastructure,
   studio-alerts, studio-prober, studio-os, signews-api, signews-web and
   jterrazz-web. Keep the existing Grafana webhook in place during the observation period.

## Create six monitors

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

Wait for a green check on each URL. An unexpected redirect needs investigation.
Leave the mobile monitor active while installed clients use that address.

## Create two heartbeats

1. In [Heartbeats](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor/)
   choose **Create heartbeat**. Name it **Alert chain**, set **Expect a
   heartbeat every** to five minutes and grace to fifteen minutes. Enable
   email and Slack, then save. The deadline is twenty minutes after a ping.
2. Store its private URL directly in Infisical, project `studio-infrastructure`,
   environment `prod`, folder `/applications/studio-alerts`, key `HEARTBEAT_URL`.
   Create it **before** the relay rollout. Never paste either URL into a PR,
   chat, log or shell history.
3. Repeat for **Watch** with period 24 hours and grace two hours. Put that URL
   in the infrastructure repository's Actions secret `WATCH_HEARTBEAT_URL`.
   Only a green scheduled run renews it. The daily schedule is 07:17 UTC.
4. After the lead rolls out the relay, restart Grafana through the controlled
   release procedure to refresh the mounted policy. Confirm first receipt for
   each heartbeat in Better Stack. Never seed a healthy status by hand.

## Prove delivery before removing the direct route

Use an authorized rehearsal and independent email. Confirm an opening, update,
resolution and thread in both Slack channels. Exercise a stopped relay, DNS
loss, Slack refusal, unavailable metrics and a missing watchdog one at a time.
For each fault, verify that pings stop, an incident arrives by email and
recovery follows a genuine fresh ping. Check the scheduled Watch deadline
independently. Record times and outcomes only.

Then record at least 48 continuous healthy hours with both witnesses active.
Restart the observation period after any unexplained gap. Keep the direct
route if a test or receipt is missing. Remove its unused contact only after
the new routing tree is loaded. Revoke its webhook last.
