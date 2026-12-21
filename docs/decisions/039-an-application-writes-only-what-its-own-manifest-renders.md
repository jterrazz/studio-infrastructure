# ADR-039: An application writes only what its own manifest renders

**Status:** Accepted
**Date:** 2026-12-15

## Context

An application deploys itself, with its GitHub identity, to the same API server as
the platform. The ownership policy of
[ADR-017](017-app-repositories-deploy-as-their-github-oidc-identity.md) already
held it to its namespaces, its secrets folder and its data directory. The security
audit of 2026-12-14 found what was still open, and reproduced each case against a
real API server:

- a volume's name and path were not bound to the application that claimed it (F1);
- a route could name a Service of another namespace, Traefik's internal API, a
  `serversTransport`, or any host of our zones (F2);
- a Middleware could forward a request anywhere (`forwardAuth`, `plugin`);
- the Infisical operator writes wherever a resource tells it to, with rights over
  the whole cluster (`managedKubeConfigMapReferences`, `tokenSecretReference`)
  (F19);
- an application's namespace had no network baseline, and could take a platform
  name;
- a published chart version could be overwritten in the registry (F3);
- the OIDC rule trusted the account's name, which someone else can register again
  later.

## Decision

An application may write exactly the objects `charts/manifest` renders for it, in
the shape it renders them, and nothing else. The admission policy
`app-deployer-ownership` enforces it.

| Object | What is admitted |
| --- | --- |
| **Volume** | named `<instance>-<volume>`; a hostPath of type `Directory` under `/srv/studio/volumes/applications/<app>/<environment>/`; claimed (`claimRef`) from the namespace of an instance of the repository's application, in `prod` or `staging` |
| **Route** | for one host granted in `policy/applications.yaml`, on `websecure` or `tunnel`; to Services and Middlewares of its own namespace, by plain name, `kind: Service` only; with the keys the chart writes and no other |
| **Middleware** | strips a prefix or redirects |
| **Service** | a ClusterIP |
| **InfisicalSecret** | the keys the chart writes, at every level |
| **Network policy** | names its peers, or the public internet without the private ranges. An application granted `records` also dials port 6443 |
| **Namespace** | `<app>-<environment>`; never `default`, `kube-*`, `host` or a service namespace |
| **Certificate** | none: `app-namespace-admin` grants nothing on `cert-manager.io` |
| **Record** | passes `record-identity`, like any writer's, the platform's included ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)) |

Three rules sit outside the policy:

- **Traefik's `allowCrossNamespace` is `false`.**
- **The registry never lets a chart version change.** Zot grants read and create on
  `charts/**`, never update or delete. The publisher fails a deploy whose chart
  differs from the one published at its version.
- **The OIDC rule also requires `repository_owner_id`**, which cannot be registered
  again.

## Consequences

- **This is an allowlist.** A new key in a chart template needs a new admission rule
  in the same change. The admission tests (`specs/specs/admission`) run on a
  throwaway cluster, never on the live one.
- **No legacy exception remains.** The clause that admitted `spwn-web` on the frozen
  `app` chart (`legacyChartApps`) is gone: its repository holds a `manifest.yaml`.
- **A volume's directory must exist before the first deploy.** With `Directory`, the
  kubelet creates none.
- **When this was decided, the Tailscale rule for CI awaited a console change.**
  [ADR-048](048-the-tailnet-policy-grants-people-by-group-and-machines-by-tag.md)
  records the policy that followed.
- **VictoriaMetrics has a read-only door**, its `query` port (ADR-035).

## Revisions

Revised 2026-12-18. Registry credentials stay shared. The operator uses
`studio-host` under the exception recorded in [Security](../concepts/security.md#what-the-gates-do-not-cover).

Revised 2026-12-16: a volume is a `Directory` under `/srv/studio/volumes/applications/`, a namespace is always `<app>-<environment>`, hosts are granted in `policy/applications.yaml`, and the spwn-web clause is gone.

The owner accepted it on 2026-12-15 ("accept them all").
