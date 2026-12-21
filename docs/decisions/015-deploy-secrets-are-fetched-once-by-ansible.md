# ADR-015: Deploy secrets are fetched once by Ansible; workload secrets are synced by the operator

**Status:** Accepted
**Date:** 2026-10-24

## Context

Every secret is in Infisical, project `studio-infrastructure`, environment `prod`.
Two kinds of reader need them: the deploy itself (the Cloudflare tokens, the
registry account, Grafana's administrator password, the Tailscale pair) and the
workloads in the cluster.

- **A secret checked only where it is used** fails halfway through a deploy. One
  with a default is worse: the deploy is green, with a known password.
- **Secrets leak along the way**: through a shell (a `$` or a backtick in a token,
  a bcrypt hash full of `$`), through a command line (`ps`), through Helm's release
  Secrets and `helm get values`.

## Decision

Ansible fetches the deploy's own secrets once, before anything changes. The
Infisical operator, in the cluster, syncs each workload's.

### For the deploy

- **One list**, `infisical_secrets` in `group_vars/all/deploy-secrets.yml`.
  `roles/controller_secrets` fetches it on the controller (the laptop or the
  runner) before any other role, and fails on a missing key before anything
  deploys.
- **Each folder is fetched by name, never recursively**, so short key names can
  repeat. Entries marked `scope: site`, the Tailscale pair, are fetched only by
  `site.yml`.
- **`studio-host` is the identity that fetches.** It comes from
  `~/.config/studio-infrastructure/.env` or from GitHub's secrets, since Infisical
  cannot hand out its own key. The play keeps it, because the operator in the
  cluster needs it too.
- **The fetch is an `include_role`**, not a role with a `when:`. A role's `when:`
  is inherited by each task and judged for each item: the loop stopped after its
  first secret, and the first CI deploy failed (fixed in c711e12).
  `apply: tags: [always]` includes it in targeted runs.
- **Secrets are written through the Kubernetes module**, never a shell
  `--from-literal`. htpasswd reads the password on its input, never as an argument.
- **The registry account's name comes from Infisical too.** A rotation overlaps
  two accounts, `deploy` and `deploy-next`. A name written in the code regenerated
  a line for an account nobody used, and no image could be pulled on 2026-09-06.

### For the workloads

- **One `InfisicalSecret` per unit**, rendered by the manifest chart for the
  unit's derived folder and synced into `<unit>-secrets`. These Secrets outlive
  their release (`Orphan`), so removing one does not log a service out.
- **The registry's pull secret puts no credential in the chart.** The operator
  writes `registry-credentials` from the `studio-ci` project (`prod`, the
  `REGISTRY_PULL_*` pair). CI logs in with `REGISTRY_PUSH_*` from the same project.

Four properties of that pull secret matter, and only the unit tests check them:

1. Its type is `kubernetes.io/dockerconfigjson`. The kubelet accepts an `Opaque`
   one in `imagePullSecrets`, then ignores it.
2. Its name is a literal, shared by the Deployment and CronJob templates.
3. Its template is built with `dict | toJson` and passed verbatim; JSON written by
   hand breaks on a `"` in a password. It includes `auth`, which containerd
   prefers.
4. Only an image from our registry gets it. It never uses `includeAllSecrets`,
   which would copy every other value at that path.

## Consequences

- The runner writes nothing to disk, and no secret has a default.
- A missing secret fails the deploy before anything has changed.
- To rotate a deploy secret, edit Infisical and deploy. The registry password
  needs the overlap procedure in
  [Rotate a credential](../guides/rotate-a-credential.md).

## Revisions

Revised 2026-12-18 to keep `studio-host` outside the checkout.

Revised 2026-12-16: the list is `group_vars/all/deploy-secrets.yml`, read by the `controller_secrets` role, and the registry has a push pair and a pull pair.

Revised 2026-12-15: every folder is derived (`/host`, `/services/<capability>/<service>`, `/applications/<app>`), and a unit's keys sync into `<unit>-secrets` ([ADR-036](036-the-infisical-tree-mirrors-the-repository.md)).

Written 2026-10-24 from the comments in `group_vars`, `src/ansible/roles/secrets`,
`roles/platform` and the app chart's registry pull-secret tests (commits
52aa825 and c711e12) that this record replaces.
