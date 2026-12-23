# Traefik

The door of the cluster. Every web request, public or private, arrives here and leaves
for the right unit ([upstream](https://traefik.io/traefik/)).

## Why it is here

k3s, the small Kubernetes we run, already ships Traefik. Another controller would be one
more thing to upgrade, for nothing on a single machine. k3s installs it in `kube-system`.
This folder holds only its settings.

Those settings matter. Traefik's Service is also the gate of the private network: it
accepts Tailscale's address range and no other
([ADR-003](../../../../../docs/decisions/003-traefiks-service-is-the-tailnet-gate.md)).

## How it works

```text
 visitors          private network
    │                     │
 cloudflared              │ 443
    │ 8090                │
 ┌──┴─────────┬───────────┴──┐
 │  tunnel    │   websecure  │
 │  public    │   private    │
 │  routes    │   routes     │
 └──┬─────────┴───────────┬──┘
    └────── the unit ─────┘
```

A route belongs to one door only. A request from the internet can therefore never reach a
private route.

| Door | Encryption | Limit on requests |
| --- | --- | --- |
| `tunnel` | ends at Cloudflare | per visitor |
| `websecure` | ends here, with [cert-manager](../cert-manager/README.md)'s certificates | none |
| `web`, port 80 | none: it redirects to `websecure` | |

**Every site is measured for free.** Traefik counts the requests, errors and delays of each
route, and writes one log line per request. The dashboard Host > Ingress shows both.

**The private door has no limit**, because the whole private network would share it.
OpenKnowledge loads about 350 files at once and was once refused by its own page.

## Its limits

- **A route can only point inside its own namespace**, so no unit can publish another.
- **Health checks go around it.** They call each unit directly. If Traefik stops, Traefik
  turns red, not the whole estate.
- **The access log is anonymous.** No visitor address, header or query string: a query
  can hold the token of a password reset
  ([ADR-027](../../../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).

## What can go wrong

- **A misspelled setting can open the ports.** Traefik's chart ignores a key it does not
  know, silently. After a k3s upgrade, compare `upstream/helm-chart-config.yaml` with the
  new chart. Then run `kubectl -n kube-system get svc traefik -o yaml`: it must show a
  source range and no `nodePort`. A live test checks both.
- **A long upload is cut with a 499.** Pushing a container image can take longer than the
  default 60 seconds. `readTimeout` is 10 minutes for that reason.
- **A renamed host goes silent for about two seconds.** Serve both names first
  ([Rename a host](../../../../../docs/guides/rename-a-host.md)).
- **The image is pinned here, not by k3s**, to get security fixes sooner. Remove the
  override when k3s ships v3.7.22.

## Alerts

These checks are the only view of the door from the inside. Confirm a public outage from
outside first ([who can see what](../../telemetry/README.md#who-can-see-what)).

### process-up

Why: every site, public and private, goes through Traefik. If it is dead, all of them are down, while the checks of the units stay green because they do not use the door.

Respond: run
`kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik`, then read the
pod's events and its previous log. Recovered when the scrape answers and a private
site loads.

### served-certificates

Why: Traefik still serves a certificate with under 14 days left. cert-manager may have renewed it, but clients see the old one and will be refused when it expires.

Respond: compare what is served (`openssl s_client`) with the expiry of the
Certificate object. If only the served one is old, restart Traefik to reload it.
If both are old, follow `host-certificate-expiring` of
[host](../../../host/README.md#host-certificate-expiring). Recovered when clients
receive the new expiry.

### server-errors

Why: over 5% of all requests have failed with a server error for ten minutes. When several sites fail together, the cause is the door or something they share.

Respond: open Host > Ingress and sort the errors by route. One route points to its
unit. All routes point to Traefik or the node. Recovered when the share is under
5%.
