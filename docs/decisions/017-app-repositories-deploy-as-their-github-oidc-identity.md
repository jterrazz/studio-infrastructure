# ADR-017: App repositories deploy as their GitHub OIDC identity and own what they create

**Status:** Accepted
**Date:** 2026-10-24

## Context

Each app repository deploys itself from its own CI: it creates its
namespaces, its PersistentVolume, and runs `helm upgrade` there. That used
to need a stored cluster credential shared by every repository, which made
any one repository's CI a cluster admin over all the others.

## Decision

The apiserver trusts GitHub Actions' OIDC issuer directly, and what an
identity may do is RBAC plus one ValidatingAdmissionPolicy.

- **Identity.** A workflow of `jterrazz/<repo>` on `main` or a `v*` tag
  (the `deploy: release` environments deploy from one), asking for the
  audience `cluster.oidcAudience` of `files/names.yaml`, authenticates as user `github:jterrazz/<repo>`
  in group `github-actions:jterrazz`. The token is minted per job and expires
  with it; nothing is stored. The claim rules are the whole trust boundary:
  without the `repository_owner` rule any public repository could mint an
  accepted token, without the ref rule any branch could deploy. The audience
  has one home, `files/names.yaml`, which the published manifest chart
  carries to studio-actions and the k3s template reads.
- **RBAC.** Cluster-wide, the group gets `app-deployer` (namespaces
  get/create/update/patch, PersistentVolumes, RoleBindings, and `bind` on
  `app-namespace-admin` only). Inside a namespace, the repository binds
  `app-namespace-admin` to itself (the manifest chart's kinds, Helm's release
  Secrets, the reads `--wait` needs; no exec, no RBAC, no Pod Security
  labels). Nothing grants a read across namespaces: admission sees writes,
  never reads, so a cluster-wide `list secrets` would leak every Secret
  whatever the policy says.
- **Ownership, by policy.** A repository creates its namespaces on its first
  deploy and owns them through the `studio.jterrazz.com/repository` label
  (the bare name, since a label value
  cannot hold a `/`). For any write by a `github:` identity: a namespaced
  object's namespace must carry its label; a Namespace or PersistentVolume
  must carry it on create, keep it on update and delete, and cannot move it;
  a Namespace may not opt out of Pod Security; a PersistentVolume is a
  hostPath under `/srv/studio/volumes/applications/<app>/<environment>/`,
  never the node's root, a service's directory or another app's; a RoleBinding binds `app-namespace-admin` to the
  requester and nobody else. The existing namespaces and volumes were
  labelled once by hand on 2026-10-24, from each Deployment's repository
  annotation.

## Consequences

- No credential to rotate or leak; a repository's reach ends at the
  namespaces it created.
- A host is owned since 2026-12-15: an application routes only the hosts
  `policy/applications.yaml` grants it, which the ownership policy reads as a
  parameter ([ADR-039](039-an-application-writes-only-what-its-own-manifest-renders.md)).
  Until then a repository could declare an IngressRoute for any name in our
  zones from its own namespace.
- How an app deploy authenticates, from the app's side, is
  [the deploy contract](../reference/deploy-contract.md#how-a-deploy-authenticates).

## Revisions

Revised 2026-12-16: the label is `studio.jterrazz.com/repository`, a volume sits under `/srv/studio/volumes/applications/`, the audience lives in `files/names.yaml`, and a host is granted in `policy/applications.yaml`.

Revised 2026-10-27: the ownership label is `studio.jterrazz.com/repository`; the policy
also holds an app namespace to the app its labels state and that app to the repository,
and an app's InfisicalSecret to `/<app>` in its own environment ([ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md)).

Revised 2026-12-15: the ownership policy admits from an application only the objects its manifest renders, in their shape, and binds a volume to its claim ([ADR-039](039-an-application-writes-only-what-its-own-manifest-renders.md)).

Written 2026-10-24 from the comments in `src/kubernetes/cluster/app-deployers/`,
`group_vars` and the k3s authentication template (commits 4584007 and
f244821) that this record summarises; the authentication template keeps its
comments, since it is rendered onto the node.
