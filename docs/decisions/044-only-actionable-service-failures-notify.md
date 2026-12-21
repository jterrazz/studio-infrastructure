# ADR-044: Only actionable service failures notify

**Status:** Accepted
**Date:** 2026-12-16

## Context

Alerts failed in two opposite ways: silence when everything stops, and noise when
nothing is wrong.

- **A stopped Mac takes everything down together**: the probes, the rules and the
  path that delivers a message.
- **A broken query can make dozens of healthy containers look down.**
- **One failure can wake the same person twice**, once for a database and once for
  the service it stops.

## Decision

A notification is a request for action, and something outside the machine watches
the machine. This amends
[ADR-028](028-an-alert-is-one-slack-message-that-resolves-in-place.md) and
[ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md).

### What notifies, and how loudly

- **Every firing check notifies**, details included, by its declared severity. A
  detail stays out of the public verdict.
- **Critical means** public harm now, or an irreversible loss about to happen.
- **Internal tools and staging warn.**
- **Messages leave at every hour.** Only the first critical post mentions the
  channel.

### What watches from outside

- **Five monitors** cover the public verdict and the active public sites. The
  retiring `signews-next` host stays available to the App Store build, without a
  monitor.
- **The Alerting heartbeat** witnesses fresh probe data, Grafana, the relay and Slack
  access.
- **The Infrastructure heartbeat** is renewed by Watch, only after both vantages and the drift check
  pass:
  on the daily schedule, or in an explicit heartbeat test on `main`. Ordinary runs
  and deploys leave its deadline alone.
- **Email stays independent of Slack.**

### One incident stays one incident

- **Its identity survives a change of pod or of wording.**
- **Missing data and evaluation errors are separate.** An error is reported once per
  source and per batch.
- **The relay acknowledges after delivery.** A rejected batch can return at the next
  group interval, resolutions included. Delivery is not guaranteed.

## Consequences

- **Alerts need tests.** Exercise thresholds, persistence and recovery with
  synthetic series. Test provisioning and notification on real engines, with an
  isolated receiver.
- **A request budget misses machine outages.** Report external availability beside
  the objective: 99.5% of answers without a server error, over thirty rolling days.
- **Every incident goes through the Studio bot.** CI uses the Studio webhook,
  independently. After a routing change, verify both severities in Slack.
- **Keep existing rule identifiers where possible.** One loss of state history during
  the migration was acceptable. Resolve active incidents before a change of identity
  or channel.

## Revisions

Revised 2026-12-21, to include Watch's drift check.

Revised 2026-12-16 to record the founder’s external monitor coverage and relay-only routing.

Revised 2026-12-17 to allow an explicit Watch heartbeat test on main.

Revised 2026-12-19 to notify on both levels while keeping public health scoped to service checks.
