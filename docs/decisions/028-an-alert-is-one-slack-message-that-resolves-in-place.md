# ADR-028: An alert is one Slack message that resolves in place

**Status:** Accepted
**Date:** 2026-10-25

## Context

Grafana sent its alerts to Slack through an incoming webhook, with its default
template. Three things were wrong.

- **A message was hard to read**: a block of text with every label in it, and
  bold written as `**`, which Slack does not render.
- **A channel did not say what was still open.** A resolved alert arrived as a
  second message below the first, so the channel read as a pile of red and
  green.
- **Every link pointed at `http://localhost:3000`**, since Grafana had no
  `root_url`.

Grafana 13 cannot do better by itself. Its Slack integration never edits a
message and never replies in a thread. The request to change that is closed as
not planned (grafana/grafana#93047). Only Grafana IRM, a separate product, uses
threads.

## Decision

Each incident is one Slack message, which a small relay of our own edits until
the incident resolves.

- **The relay owns the Slack side.** `studio-alerts`, an application in its own
  repository, receives Grafana's webhook and calls the Slack Web API with a bot
  token. An incident is an alert's fingerprint and the time it started. The relay
  posts one message for it, edits that message as the alert fires again, then
  turns it green when it resolves and replies in its thread for the record.
- **The relay keeps no state.** Each message carries metadata naming its
  incident. The relay finds it again with `conversations.history`, from the
  incident's start. A restart loses nothing.
- **Grafana sends every incident through the relay.** A separate receiver calls
  the same service for the watchdog
  ([ADR-044](044-only-actionable-service-failures-notify.md)). Grafana has a
  `root_url`, so every link is absolute.

### What a message says

- Colour and dot: open or resolved.
- Title: `<app> · <problem>`.
- One sentence for the impact, from the rule's `summary`.
- Fields: the environment, since when, and the value against its threshold, from
  the rule's `value`, for example
  `{{ humanizePercentage $values.B.Value }} free (alert under 10%)`.
- Buttons: the panel that explains it
  ([ADR-027](027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)),
  the runbook, and a silence.

### Two levels, one channel each

| Level | Means | Examples | Where |
| --- | --- | --- | --- |
| `critical` | users are affected now, or will be within hours without action | a full disk, a Deployment down, the gateway answering 503, its Claude login refused | `#alerts-critical`. The first post mentions `@here` |
| `warning` | degraded or drifting, no impact yet, handled during the day | memory, a crash loop, a stale backup, a certificate two weeks from expiry | `#alerts-warning`, never a mention |

There is no `info` level. An alert asks for an action; what needs none is a
dashboard or a digest.

## Consequences

- **The bot token and both channel identifiers** live in Infisical, under
  `/applications/studio-alerts`. CI owns the only incoming webhook.
- **The network policy is the relay's only authentication.** Grafana's namespace
  alone may reach it.
- **When Slack fails, the relay answers 502 and Grafana retries.** A stopped relay
  needs monitoring from outside the cluster.
- **The message format belongs to the relay's repository.** This record fixes only
  what each element is for.

## Revisions

Revised 2026-12-16: the Infisical folders follow the tree, the relay's namespace is `studio-alerts-prod`, and ADR-044 defines severity and independent monitoring.
