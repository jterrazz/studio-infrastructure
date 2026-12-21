# ADR-017: App repositories deploy as their GitHub OIDC identity and own what they create

**Status:** Accepted
**Date:** 2026-10-24

## Context

Each application's repository deploys itself from its own CI: it creates its
volume and runs `helm upgrade` in its namespaces. That used to need one
cluster credential, stored in every repository. Any one repository's CI was
therefore an administrator over all the others.

## Decision

The API server trusts GitHub's own signed identity for a job, so no repository
stores a credential. Kubernetes permissions (RBAC) and one admission policy decide
what that identity may do.

### Identity

- **Who is accepted.** A workflow of `jterrazz/<repo>`, on `main` or a `v*` tag
  (which `deploy: release` environments use), becomes the user
  `github:jterrazz/<repo>` in the group `github-actions:jterrazz`.
- **The token is made for one job** and expires with it. Nothing is stored.
- **The claim rules are the whole trust boundary.** Without the
  `repository_owner` rule, any public repository could make an accepted token.
  Without the ref rule, any branch could deploy.
- **The audience has one home**, `cluster.oidcAudience` in `files/names.yaml`. The
  published chart carries it to studio-actions, and the k3s template reads it.

### Permissions

- **Across the cluster**, the group gets `app-deployer`: read a namespace, and
  manage volumes.
- **Inside a namespace**, the platform binds `app-namespace-admin` to the
  repository. It
  covers the kinds the manifest chart renders, Helm's release Secrets and the
  reads `--wait` needs. It allows no exec, no change of permissions and no Pod
  Security label.
- **Nothing grants a read across namespaces.** Admission judges writes, never
  reads: a cluster-wide `list secrets` would leak every Secret, whatever the
  policy says.

### Ownership

The platform creates each namespace from `policy/applications.yaml` and marks its owner
with the label `studio.jterrazz.com/repository`, which holds the bare name because a label
cannot contain a `/`. For any write by a `github:` identity, the policy requires what
follows. The rules on namespaces and RoleBindings are a second barrier, since RBAC
already refuses those writes:

- **a namespaced object** to sit in a namespace that carries its label;
- **a Namespace or a volume** to carry the label at creation, keep it on update
  and delete, and never move it;
- **a Namespace** not to opt out of Pod Security;
- **a volume** to be a host directory under
  `/srv/studio/volumes/applications/<app>/<environment>/`, never the node's root,
  a service's directory or another application's;
- **a RoleBinding** to bind `app-namespace-admin` to the requester and nobody
  else.

The namespaces and volumes that already existed were labelled once, by hand, on
2026-10-24, from each Deployment's repository annotation.

## Consequences

- There is no credential to rotate or leak. A repository reaches only the
  namespaces assigned to it.
- Since 2026-12-15 a host is owned too: an application routes only the hosts that
  `policy/applications.yaml` grants it, which the ownership policy reads as a
  parameter
  ([ADR-039](039-an-application-writes-only-what-its-own-manifest-renders.md)).
  Before, a repository could declare a route for any name in our zones.
- How a deploy authenticates, seen from the application, is in
  [the deploy contract](../../src/kubernetes/policy/README.md#what-its-deploy-may-write).

## Revisions

Revised 2026-12-21, to match the code since 2026-12-17: the platform creates and binds each application namespace.

Revised 2026-12-16: the label is `studio.jterrazz.com/repository`, a volume sits under `/srv/studio/volumes/applications/`, the audience lives in `files/names.yaml`, and a host is granted in `policy/applications.yaml`.

Revised 2026-10-27: the ownership label is `studio.jterrazz.com/repository`; the policy
also holds an app namespace to the app its labels state and that app to the repository,
and an app's InfisicalSecret to `/<app>` in its own environment ([ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md)).

Revised 2026-12-15: the ownership policy admits from an application only the objects its manifest renders, in their shape, and binds a volume to its claim ([ADR-039](039-an-application-writes-only-what-its-own-manifest-renders.md)).

Written 2026-10-24 from the comments in `src/kubernetes/cluster/app-deployers/`,
`group_vars` and the k3s authentication template (commits 4584007 and
f244821) that this record summarises; the authentication template keeps its
comments, since it is rendered onto the node.
