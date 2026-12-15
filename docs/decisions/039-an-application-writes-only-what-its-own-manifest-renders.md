# ADR-039: An application writes only what its own manifest renders

**Status:** Accepted
**Date:** 2026-12-15

The owner accepted it on 2026-12-15 ("accept them all").

## Context

The ownership policy of [ADR-017](017-app-repositories-deploy-as-their-github-oidc-identity.md)
held an application to its namespaces, its secrets folder and a hostPath under
its directory. The security audit of 2026-12-14 found what it left open, each
reproduced against a real API server:

- a volume's name and path were not bound to the app that claimed it (F1);
- a route could name a Service of another namespace, Traefik's internal API,
  a `serversTransport`, or any host of our zones (F2);
- a Middleware could forward a request anywhere (`forwardAuth`, `plugin`);
- the Infisical operator writes wherever a CR tells it to, with cluster-wide
  rights (`managedKubeConfigMapReferences`, `tokenSecretReference`) (F19);
- an app namespace had no network baseline, and could take a platform name;
- a published chart version could be overwritten in the registry (F3);
- the OIDC rule trusted the account's name, which can be re-registered.

## Decision

The policy `app-deployer-ownership` admits from an application's identity the
objects `charts/manifest` renders for it, in the shape it renders them, and no
other:

- **A volume** is `<instance>-<volume>`, a hostPath under
  `/var/lib/k8s-data/<instance>`, claimed (`claimRef`) from the namespace of an
  instance of the deploying repository's app, in an environment of the closed
  list (`prod`, `staging`).
- **A route** names Services and Middlewares of its own namespace by plain
  name, `kind: Service` only, on `websecure` or `tunnel`, for one host granted
  to the app in `applicationHosts`, with the keys the chart writes and no
  other. Traefik's `allowCrossNamespace` is `false`.
- **A Middleware** strips a prefix or redirects. **A Service** is a ClusterIP.
- **An InfisicalSecret** holds the keys the chart writes, at every level.
- **A NetworkPolicy** names peers, or the public internet with the private
  ranges left out; an Application granted `records` also dials port 6443.
- **A namespace** is `<app>-<environment>` or `<app>`, never `default`,
  `kube-*` or `platform-*`. No Certificate: `app-namespace-admin` grants
  nothing on `cert-manager.io`.
- **A Record** of any writer, the platform's included, passes
  `record-identity` ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
- **Outside the policy**: zot grants `charts/**` read and create, never
  update or delete, and the publisher fails a deploy whose chart differs from
  the one published at its version; the OIDC rule also requires
  `repository_owner_id`.

## Consequences

- An allowlist: a new key in a chart template is a new admission rule in the
  same change, and the admission specs (`specs/specs/admission`, 104 cases)
  run on a throwaway cluster, never on the live one.
- `spwn-web`, on the frozen `app` chart, is admitted by a temporary clause
  (`legacyChartApps`): its secrets folder `/spwn-web` and a volume that names
  no claim. Removing it is the day its repository holds a `manifest.yaml`.
- Deliberately not done: the nftables forward chain, `restricted` Pod Security
  by default, a read-only door to VictoriaMetrics, one registry push account
  and one Infisical identity per repository, Tailscale ACLs for CI.
