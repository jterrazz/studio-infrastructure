# Respond to an alert

What to do, in order, when a notification arrives: decide where the failure
is, make the first gesture, and confirm recovery from the place that first saw
it.

> **For:** whoever received a Slack message, an email from the external
> monitor, or a red workflow. **Before:** nothing; start here.
> **Next:** [the catalogue](../reference/alerts.md) for the alert's own entry,
> [Operate](operate.md) for the commands.

## When to use this

Start here for any notification. Follow the runbook link when present.
For a rule or check without a working link, open the owning unit in
[the catalogue](../reference/alerts.md) and follow its name.

## 1. Note the facts, then find the layer

Write down the first failure time, the environment and the last known
success. Then read which layer spoke: it says where to look.

```mermaid
flowchart TD
  N["A notification"] --> W{"Who sent it?"}
  W -->|"external monitor, email"| E{"Several public<br/>sites at once?"}
  E -->|yes| M["Machine, tunnel, ingress:<br/>step 2"]
  E -->|no| U1["One unit: step 3"]

  W -->|"Slack, a unit's folder"| K{"Its name?"}
  K -->|"DatasourceError<br/>DatasourceNoData"| D["The telemetry itself:<br/>step 4"]
  K -->|"anything else"| U2["One unit: step 3"]

  W -->|"a failed workflow"| C["CI: step 5"]
  W -->|"a missed heartbeat"| H["Alerting or Infrastructure<br/>step 6"]
```

A green public result can coexist with a broken internal dependency, and the
reverse: trust the layer that saw the failure, not the one that did not.

## 2. Several journeys fail together

Start from the outside in: the Mac is on and on the network, the VM runs,
`cloudflared` holds its tunnel, Traefik answers. `https://health.jterrazz.com/healthz`
tells which: no answer or an edge error is the machine or the tunnel; a 503
with a null timestamp is the prober; `failing` is a unit, so continue at
step 3. [Operate](operate.md) has the commands.

## 3. One unit fails

1. Open the alert's entry in [the catalogue](../reference/alerts.md): its
   `Why` says what is at stake, its owner link gives the first gesture.
2. Open the unit in Studio OS. A failing service check is the symptom; the
   failing detail checks under it are the cause.
3. Compare the latest prober cycle with the Record: the newest
   `studio_check_success` sample for the namespace, the unit and the check,
   and `studio_check_failure` for the reason. An identity absent since a
   prober restart is not a healthy one.
4. Confirm against the endpoint itself, from inside the cluster, before
   changing anything.

## 4. The telemetry itself fails

- **`DatasourceError`**: the query failed. Check the shared source first
  (VictoriaMetrics or VictoriaLogs answer, Grafana reaches them), then the
  rule's own query.
- **`DatasourceNoData`**: the series is missing. Look at the named rule, its
  scrape target and whether its producer ran at all.
- **Rules stopped changing after a deploy**: compare the rule uids in the
  alert ConfigMaps, in the sidecar's mounted files and in Grafana. Let the
  sidecar catch up, and resolve missing or paused rules before any cleanup.

## 5. A workflow failed

Open the linked run and read the first failed job and its intended targets.
Compare each deployed image digest and readiness with the plan. A skipped or
cancelled run needs checking when a release was expected.

## 6. A heartbeat was missed

For **Alerting** (five minutes plus fifteen minutes of grace), check the
last fresh prober cycle, rule state, Grafana notification failures and
relay delivery outcomes. Then check DNS from a pod, the bot's channel
membership, read and write permissions and rate limits. Reconcile missing
messages and thread replies. A fresh ping confirms reads only.

For **Infrastructure** (24 hours plus two hours of grace), compare the
scheduled Watch run with both job conclusions and the final ping. A manual
run resets the deadline only when `renew_heartbeat` is enabled and the
ping succeeds. Check for a missed schedule even after a successful test.

## Silence only with an end

There are no quiet hours. For a planned window (a rehearsed upgrade, a
datastore migration) put one silence in Grafana with an end time, the
narrowest matcher that covers the work, and the pull request's link as its
comment. A silence without an end is a fault: it outlives the reason for it.

## Prove it

Recovery is confirmed from the vantage that saw the failure, never from
another one.

- a fresh `studio_check_success` sample at 1 for the same identity;
- the Slack message turned green, with its reply in the thread;
- or the external monitor's recovery email.

For a pipeline incident, check the newest public item separately: a
successful run does not prove a publication. Then record the impact, the
remedy and the evidence, without credentials or webhook bodies.

## If it goes wrong

- **The message never resolves.** The rule's identity changed while it was
  open (a renamed uid, a changed label). Confirm the fact is healthy, then
  close the orphan by hand.
- **The same incident arrives twice.** A cause is notifying beside its
  symptom: make the cause a `detail` check
  ([Add an alert](add-an-alert.md#1-find-its-one-home)).
- **Nothing arrived at all, and something was down.** That is a finding of
  its own: note which layer should have seen it, and add the missing alert or
  the missing witness.
