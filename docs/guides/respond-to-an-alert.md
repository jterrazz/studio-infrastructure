# Respond to an alert

What to do when a message arrives: find which layer failed, make the first gesture,
and confirm recovery. Start here, whatever the message.

> Commands: [Operate](operate.md). Every alert: run
> `make -s generate VIEW=alerts`.

## 1. Follow the runbook, or find the layer

**If the message has a runbook link, open it.** It gives the first gesture and what
proves recovery. Note when the failure began and the last known success.

Otherwise, who sent the message tells where to look.

```mermaid
flowchart TD
  N["A message"] --> W{"Who sent it?"}
  W -->|"Better Stack"| E{"Which one?"}
  E -->|"several sites"| M["Step 2<br/>the machine"]
  E -->|"one site"| U1["Step 3<br/>one unit"]
  E -->|"a heartbeat"| H["Step 6"]

  W -->|"Studio, for a unit"| U2["Step 3<br/>one unit"]
  W -->|"Studio, DatasourceError<br/>or DatasourceNoData"| D["Step 4<br/>the telemetry"]
  W -->|"a workflow"| C["Step 5"]
```

Trust the layer that saw the failure. A green result elsewhere does not cancel it.

## 2. Everything public fails

Work from the outside in. Ask `https://health.jterrazz.com/healthz`:

| Answer | Look at |
| --- | --- |
| nothing, or a Cloudflare error | the Mac, then the virtual machine, then the tunnel |
| `503` without a timestamp, or `stale` | the prober |
| `503`, `failing` | one unit: step 3 |
| `200` | the path of that site alone: DNS, route, certificate |

The commands are in [Operate](operate.md#3-match-the-symptom).

## 3. One unit fails

1. **Read its entry** in the unit's README, under Alerts.
2. **Open the unit in Studio OS.** The failing `service` check is the symptom. A
   failing `detail` check is often the cause.
3. **Check that the result is fresh.** A check that vanished after a prober restart
   is not a healthy one.
4. **Call the unit yourself**, from inside the cluster, before you change anything.

## 4. The telemetry itself fails

- **`DatasourceError`**: a query failed. Check that VictoriaMetrics or VictoriaLogs
  answers and that Grafana reaches it, then look at the rule.
- **`DatasourceNoData`**: a measure disappeared. Look at what produces it.
- **Rules did not follow a deploy**: compare the rules in Grafana with the files.
  Give the sidecar time to load them before you clean up anything.

## 5. A workflow failed

Open the linked run and read the first failed job. A run that was skipped or
cancelled also matters if you expected a release.

If the Deploy job had passed before the failure, look at the live platform before you
rerun. Nothing is rolled back automatically.

## 6. A heartbeat was missed

| Heartbeat | Expects | Look at, in order |
| --- | --- | --- |
| **Alerting** | a sign every 5 minutes, with 15 of grace | the prober, Grafana's rules, `studio-alerts`, the cluster's DNS, the bot's access to both Slack channels |
| **Infrastructure** | a sign every day, with 2 hours of grace | the last scheduled **Watch** run and its three jobs. Check that it ran at all |

While **Alerting** was silent, other messages may have been lost. Read the checks in
Studio OS as well.

A manual run of Watch resets **Infrastructure** only with `renew_heartbeat`. Use it
to replace a missed run, not to hide one.

## Silence only with an end

For planned work, create one silence in Grafana with:

- an end time;
- the narrowest filter that covers the work;
- the pull request's link as its comment.

There are no quiet hours. A silence without an end outlives its reason.

## Prove it

Confirm recovery where the failure was seen:

- the Slack message turned green, with a reply in its thread;
- the check is green in Studio OS, with a fresh date;
- or Better Stack sent its recovery.

A green pipeline does not prove a publication: look at the newest public item. Then
record the impact, the fix and the evidence, without any credential.

## If it goes wrong

| Symptom | Meaning |
| --- | --- |
| The message never turns green | the rule's identity changed while it was open. Confirm the fact, then close it by hand |
| One incident sends two messages | two alerts state one fact. Keep one ([Add an alert](add-an-alert.md#1-find-its-one-home)) |
| Something was down and nothing arrived | a finding of its own. Decide which layer should have seen it, and add the alert |
