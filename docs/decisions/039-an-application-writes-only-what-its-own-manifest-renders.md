# ADR-039: An application writes only what its own manifest renders

**Status:** Accepted
**Date:** 2026-12-15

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
  `/srv/studio/volumes/applications/<app>/<environment>/`, of type
  `Directory`, claimed (`claimRef`) from the namespace of an
  instance of the deploying repository's app, in an environment of the closed
  list (`prod`, `staging`).
- **A route** names Services and Middlewares of its own namespace by plain
  name, `kind: Service` only, on `websecure` or `tunnel`, for one host granted
  to the app in `policy/applications.yaml`, with the keys the chart writes and no
  other. Traefik's `allowCrossNamespace` is `false`.
- **A Middleware** strips a prefix or redirects. **A Service** is a ClusterIP.
- **An InfisicalSecret** holds the keys the chart writes, at every level.
- **A NetworkPolicy** names peers, or the public internet with the private
  ranges left out; an Application granted `records` also dials port 6443.
- **A namespace** is `<app>-<environment>`, never `default`, `kube-*`,
  `host` or a service namespace. No Certificate: `app-namespace-admin` grants
  nothing on `cert-manager.io`.
- **A Record** of any writer, the platform's included, passes
  `record-identity` ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
- **Outside the policy**: zot grants `charts/**` read and create, never
  update or delete, and the publisher fails a deploy whose chart differs from
  the one published at its version; the OIDC rule also requires
  `repository_owner_id`.

## Consequences

- An allowlist: a new key in a chart template is a new admission rule in the
  same change, and the admission specs (`specs/specs/admission`) run on a
  throwaway cluster, never on the live one.
- The temporary clause that admitted `spwn-web` on the frozen `app` chart
  (`legacyChartApps`) is gone: its repository holds a `manifest.yaml`.
- An application's volume directory must exist before its first deploy: the
  kubelet creates none (`Directory`).
- The Tailscale ACL for CI awaits the console change. The read-only door to VictoriaMetrics
  exists (its `query` port, [ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).

## Revisions

Revised 2026-12-18. Registry credentials stay shared. The operator uses
`studio-host` under the exception recorded in [Security](../concepts/security.md#what-the-gates-do-not-cover).

Revised 2026-12-16: a volume is a `Directory` under `/srv/studio/volumes/applications/`, a namespace is always `<app>-<environment>`, hosts are granted in `policy/applications.yaml`, and the spwn-web clause is gone.

The owner accepted it on 2026-12-15 ("accept them all").
