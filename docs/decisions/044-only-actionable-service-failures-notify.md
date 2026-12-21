# ADR-044: Only actionable service failures notify

**Status:** Accepted
**Date:** 2026-12-16

## Context

A stopped Mac takes the probes, the rules and their delivery path down with
it. A broken query can make dozens of healthy containers look down. Even
when delivery works, a database failure and the service it stops can wake
the same person twice.

## Decision

Amend ADR-028 and ADR-035. Five monitors cover the public verdict and the
active public sites. The retiring `signews-next` host stays available to the
App Store build without a monitor. **Alerting** witnesses fresh probe data,
Grafana, the relay and Slack access. Watch renews **Infrastructure** only
after both checks pass on the daily schedule or in an explicit heartbeat
test on `main`. Ordinary dispatches and deploys leave the deadline alone. Email remains independent of Slack.

Every firing check notifies. Critical means current public harm or imminent
irreversible loss. Internal tools and staging warn. Details follow their declared severity and stay outside public health. Send at every hour. Only the first critical post mentions the channel.

Keep incident identity stable across pod and copy changes. Separate missing
data from evaluation errors and report the latter once per source per batch.
Acknowledge after delivery. A rejected batch can return at the next group
interval, including resolutions. There is no durable delivery guarantee.

## Consequences

- Exercise thresholds, persistence and recovery with synthetic series. Test
  provisioning and notification on real engines with an isolated receiver.
- A request budget misses machine outages. Report external availability
  alongside the 99.5% rolling thirty-day share of non-server-error responses.
- Route every incident through the Studio bot. CI uses the Studio webhook
  independently. Verify both severities in Slack on a routing change.
- Keep existing rule identifiers where possible. One loss of state history
  during migration is acceptable. Resolve active incidents before a change
  in identity or channel.

## Revisions

Revised 2026-12-16 to record the founder’s external monitor coverage and relay-only routing.

Revised 2026-12-17 to allow an explicit Watch heartbeat test on main.

Revised 2026-12-19 to notify on both levels while keeping public health scoped to service checks.
