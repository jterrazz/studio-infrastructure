# ADR-029: An app is declared strictly, reads its own secrets, and is reached by consent

**Status:** Superseded by [ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)
**Date:** 2026-10-27

## Context

An application was then described by an `application.yaml`, rendered by an `app`
chart (version 5.x). Four things were too loose.

- **A typo deployed.** The chart ignored the keys it did not read, so `replica:`
  or `stripPrefx:` had no effect and raised no error.
- **An environment could read another's secrets.** An application chose its
  Infisical folder (`spec.secrets.path`), although the ownership policy admits
  one folder only. With `secretsEnv: prod`, the staging of signews-api read
  production's keys. The founder called it a security smell.
- **A consumer granted itself access.** Naming the model gateway in
  `platformServices` stamped a `platform-client.jterrazz.com/*` label on the pod.
  The gateway admitted that label from any namespace, so any pod able to set a
  label could reach it. Access should be granted by the provider.
- **Labels had three prefixes** (`app.jterrazz.com/`, `smoke.jterrazz.com/`,
  `platform-client.jterrazz.com/`), beside bare `app` and `environment` labels.
  The policy derived an application's name by cutting the environment off its
  namespace's name.

Two applications also had no environments of their own: studio-intelligence, the
model gateway, and studio-alerts, Grafana's Slack relay. They serve every
environment, yet each ran as `<app>-prod` and was called there by name, from
staging too.

## Decision

An application is declared under a strict schema, reads its own secrets only, and
reaches a provider only when both consent.

1. **The schema is strict.** `values.schema.json` is draft-07, with
   `additionalProperties: false` at every object level and the header
   `apiVersion: studio.jterrazz.com/v1`, `kind: Application`. A key the chart
   does not read fails the deploy.
2. **A pod drains before it stops**, with a native 5 s `preStop` sleep inside the
   default 30 s grace period. Traefik routes to a terminating pod until its
   endpoint is removed.
3. **The secrets folder is derived.** `spec.secrets` is `{ env: [KEY...] }`, read
   from `/<metadata.name>`. An optional `path` overrides it for platform releases
   only, which the admin identity deploys and the policy never judges: OpenPanel's
   four share `/studio-infrastructure/openpanel`. An application's CI identity is
   refused anything but `/<app>`.
4. **An environment names what deploys it.** `environments.<env>.deploy` is `push`
   (every push to main) or `release` (a `v*` tag, with that tag's image). Only the
   application's CI reads it.
5. **No environment reads another's secrets.** `secretsEnv` is gone. The
   `envSlug` of an application's InfisicalSecret is the release's environment, or
   `prod` for a shared application. The ownership policy enforces it against the
   namespace's `studio.jterrazz.com/environment` label.
6. **One prefix, `studio.jterrazz.com/`,** covers every key the estate invents:
   - on the namespace: `tier`, `environment`, `repository`, `app` and `scope`;
   - on the volume and the Deployment: `repository`;
   - for the smoke contract: `smoke-{probe,path,expect,location,method}`.

   Pods carry `app.kubernetes.io/{name,instance,managed-by}` and
   `studio.jterrazz.com/environment`, and are selected by name and environment.
7. **Each template resolves its spec once** and hands it to the helpers.
8. **The dead re-checks behind the catalog accessor go.**
9. **`scope: shared` declares an application every environment calls**: one
   release, environment `shared`, namespace and volume `<app>`, production's
   secrets, dashboards and alert rules, deployed as its root `deploy` says.
   studio-intelligence and studio-alerts are shared.
10. **Access is a consent from both sides.** A consumer `uses` a capability
    (`telemetry`, `intelligence`), which injects its variables and opens egress to
    its provider. The provider `serves` named applications, or `all`. It admits
    them by the `studio.jterrazz.com/app` or `tier` label of their namespaces,
    which only a namespace's owning repository sets. The catalog grants nothing.

### How the policy knows an application

The policy reads the application off the namespace's `app` label. It admits the
namespace only when its name matches its labels and its application belongs to the
deploying repository: the repository's own name, or one paired with it in an
explicit allowlist (`repositoryApplications`, `charts/cluster/values.yaml`). So no
repository can label a namespace as another's application and read
`/<that app>`.

## Consequences

- **Every Deployment the app chart renders changes selector**, and is deleted and
  recreated once. That includes the platform's: cloudflared, the registry and
  OpenPanel's six.
- **An admin adds the new labels before the first deploy of chart 6.0.0.** Existing
  namespaces and volumes carry only the old `app.jterrazz.com/repository`, which
  the policy no longer reads.
- **The two shared applications move namespace.** The volume of
  studio-intelligence moves from `/var/lib/k8s-data/studio-intelligence-prod` to
  `/var/lib/k8s-data/studio-intelligence`. Dashboards and rules that named
  `<app>-prod` name `<app>`.
- **The staging of signews-api needs its own keys** in Infisical.
- **An application is named after its repository.** One named apart (studio-os
  deploys studio-console) needs an entry in the allowlist. That entry is a grant,
  reviewed like RBAC.
- **A typo, a retired key or a cross-environment read now fails the deploy**, never
  silently.

## Revisions

Revised 2026-10-27: `branch` (`main`, `next`, or an image tag a dispatch pins) is
`deploy`, `push` or `release`; no app pinned an image tag, so that form went.

Revised 2026-12-15: the allowlist moved out of the policy's CEL into
`repositoryApplications`, `charts/cluster/values.yaml`, beside the host grants
([ADR-042](042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).
