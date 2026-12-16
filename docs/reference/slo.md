# Public service objectives

The request budget of each public journey: its target, how it is measured at
the ingress, what warns, and what the measure cannot see.

> **For:** whoever reads the `Host`, `Ingress` dashboard or received
> `host-ingress-errors-burning`. **Before:** [Alerting](../concepts/alerting.md).
> **Next:** [the catalogue](alerts.md), [Respond to an alert](../guides/respond-to-an-alert.md).

## The objective

Each production journey targets **99.5% of requests answered without a 5xx
over the trailing 30 days**: five errors per thousand requests. The dashboard
shows the successful fraction and the fraction of the error budget that
remains; a negative remainder means the budget is spent.

99.9% was rejected: on one machine, a single restart breaks it. The number is
a budget for deciding what to fix first, not a promise to a customer.

## The journeys

| Journey | Product | Public host | Traefik route names counted |
| --- | --- | --- | --- |
| `signews-api` | signews-api | `signews.jterrazz.com` | `0`, `api`, `public` |
| `signews-mobile` | signews-api | `signews-next.jterrazz.com` | `1`, `api-next`, `public-next` |
| `signews-web` | signews-web | `sig.news` | `0`, `web` |
| `jterrazz-web` | jterrazz-web | `www.jterrazz.com` | `0`, `www` |

Several names per journey because a route was renamed while its counters
kept their history: the rule sums the former and the current names. After a
route rename, check these aliases against the rendered public routes. The two
API hosts stay separate journeys: the App Store build still calls
`signews-next.jterrazz.com`, with far less traffic.

Staging, redirects on other hosts, calls inside the cluster and MCP are left
out.

## How it is measured

The source is `traefik_service_requests_total`, per route, in prod namespaces.

- Sum the increases per journey before dividing, never average ratios.
- An absent error counter means zero errors only when the total exists.
- No request at all means unknown, not healthy.

## What warns

| Rule | Fires when | Severity |
| --- | --- | --- |
| `host-ingress-errors-burning` | 5xx exceed 3% over both the last six hours and the last thirty minutes, with at least twenty errors in six hours | warning, one per journey |
| `host-ingress-series-missing` | a journey's request counter is absent for fifteen minutes, confirmed five minutes | warning |

Three percent is six times the allowed rate. The two windows keep an old
burst from warning for hours and a short blip from warning at all; the floor
of twenty errors keeps a handful of failures on a quiet night from reading as
an outage. Recovery needs either window to clear, or the count to fall under
twenty.

A fast and a slow burn-rate pair was rejected: traffic is too uneven between
journeys (millions of requests a week on one, hundreds on another) for two
tiers to carry meaning. No objective is set on latency or freshness for the
same reason: a threshold is the right shape at this volume.

## What it cannot see

- **Low traffic hides a total outage.** With no request there is no ratio.
  Better Stack checks the [monitored URLs](../guides/connect-alert-monitors.md)
  every three minutes. The retiring `signews-mobile` journey has no external monitor.
- **A machine that is off serves no 5xx.** Downtime before Traefik (the Mac,
  the tunnel, Cloudflare) is invisible here, and so are Cloudflare cache hits.
- **A 4xx counts as an answer**, even when the user cannot finish a journey.
- **A successful pipeline is not a publication.** Freshness is a check of
  signews-api, not a budget.

Review the budgets monthly beside the external monitor's time availability
where available. The two numbers answer different questions.
