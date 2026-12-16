# Traefik

The one door of the cluster: every route of every unit, public or private, is served by
it. k3s installs and runs it in `kube-system`; this unit declares its connections and
owns its values alone (`runtime.bundled`).

## Why it is here

Bundled, because k3s ships it and replacing it buys nothing. Its LoadBalancer Service
is the tailnet gate: it admits `100.64.0.0/10` alone and allocates no NodePort
([ADR-003](../../../../../docs/decisions/003-traefiks-service-is-the-tailnet-gate.md)).

## Boundaries

- Two entrypoints, two worlds: `websecure` (443) for the tailnet, `tunnel` (8090) for
  cloudflared alone. A route's `to` picks one, so a request that crossed Cloudflare
  never reaches a private route.
- It serves the wildcards cert-manager issues, through the default TLSStore; public
  routes need none of ours.
- Its shared objects (TLS options, TLSStore, Middlewares) are the `cluster` chart's;
  `allowCrossNamespace` is false, so a route references its own namespace alone.
- Checks dial each unit's Service directly, never through Traefik: an outage of Traefik
  reddens Traefik, not every unit behind it.

## Not in code

- `upstream/helm-chart-config.yaml` is a HelmChartConfig, applied by `roles/cluster`;
  k3s merges it into its own chart. Its access log is what `Host > Ingress` reads.
- Its version is k3s'.

## Alerts

Check the process scrape and ready pods. Compare the served certificate with the
issuer and confirm the failing journey from outside. Inspect server errors per
route on Host and verify fresh samples after recovery.
