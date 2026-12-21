# Registry

The private store of container images, at `registry.internal.jterrazz.com`. Every
application's deploy pushes its image here, and the node pulls it from here.

It holds the applications' images, the images this repository builds, and the
published versions of the `manifest` chart. The software is Zot
([upstream](https://zotregistry.dev)).

## Why it is here

Our images stay on the machine that runs them. They are never public, and no third
party can limit how often we pull them. Building them and pulling upstream images
still need the internet.

It is Zot because Zot deletes what nothing uses any more. The previous registry
never did
([ADR-014](../../../../../docs/decisions/014-the-registry-collects-its-own-garbage.md)).

## How it works

```mermaid
flowchart LR
  CI["Application CI<br/>on the tailnet"] -->|"pushes its image"| Z["Zot"]
  INFRA["This repository's Main workflow"] -->|"publishes the chart"| Z
  Z -->|"the pinned chart"| CI

  Z -->|"pulls, read-only account"| K["containerd on the node"]
  K --> P["Pods"]
```

- **Two accounts.** One writes, and has two names so that it can be rotated:
  `deploy` and `deploy-next`. Any other account only reads. The node pulls with the
  read-only one, through the Secret `registry-credentials` in each namespace that
  needs it.
- **A published chart version is final.** Under `charts/**`, a version can be
  created and read, never changed or deleted. What an application pins cannot move.
- **Cleaning is automatic.** It runs every 6 hours. An image goes 24 hours after it
  loses its last tag, with its attestations.
- **Deploys name an image by its digest**, a hash of its content. A running pod may
  therefore use an image that no longer has a tag.

## Boundaries

- **Nothing is readable without an account.** `/v2/` answers 401, and containerd
  relies on that answer to sign in.
- **All repositories share the push account.** One of them could overwrite another's
  image.
- **It is not backed up** (`backup: none`). Every image can be rebuilt from its
  repository, and a copy would add 3 GB each night. After a loss, rebuild every image
  and publish the chart again.

## What was rejected

- **The former registry, distribution.** It never deletes by itself. On 23 September
  2026 it held 14 GB for 10 tags. Cleaning it took a scheduled Job, a cache setting,
  a read-only mode and an alert. Zot replaced all four on 24 October 2026, with
  1.2 GB.
- **A public registry.** Every deploy would depend on it, with pull limits, and the
  images would leave the machine.
- **Another hostname.** `registry` names the role, not the software. Every image
  reference in every repository holds it, so it is never renamed.
- **A tight memory limit.** Large layers then slow it until the upload times out. The
  limit is 512Mi.

## What can go wrong

- **No pod can pull (`ImagePullBackOff`).** On the node, the registry's name must
  resolve to a tailnet address, `100.x`. The check
  [`images-pullable`](../../../host/README.md#images-pullable) sees the result.
- **CI cannot reach it, though it is healthy.** On 16 December 2026 a slow network on
  the runner's side failed a deploy. The cluster cannot see that path, but the
  workflow reports its own failure. Do not retry a release until the registry can be
  reached.
- **An image without a tag lives 24 hours.** This matters in one case: a deploy
  stops between two environments, and a pod of the old one restarts a day later on
  a node that no longer has the image. Deploy the application again.
- **A long push is cut.** Traefik must allow 10 minutes
  ([Traefik](../../networking/traefik/README.md#what-can-go-wrong)).

## Not in code

- **The accounts** are two pairs in the Infisical project `studio-ci`:
  `REGISTRY_PUSH_*` and `REGISTRY_PULL_*`. The `platform_bootstrap` role hashes them
  into the Secret `registry-auth`. To change them:
  [Rotate the registry accounts](../../../../../docs/guides/rotate-a-credential.md#2-rotate-the-registry-accounts).
- **The data** is in `/srv/studio/volumes/services/registry/zot/data`.
- **An abandoned repository stays.** Nothing removes a whole one. Those of renamed or
  archived applications were deleted by hand on 16 December 2026.

## Alerts

Nothing here is critical. The registry can block a deploy, never a visitor.

### registry-ready

Why: no deploy can finish, and a pod that must download its image cannot restart. Running pods keep serving, so nobody outside is affected yet.

Respond: check the pod, the free space of its volume and its log. Recovered when
`/readyz` answers and the node pulls one image.

### api-requires-auth

Why: the registry no longer asks for an account, so anyone on the tailnet could read every image and the code inside. The daily tests check the same promise from outside the cluster.

Respond: check the access policy in `upstream/config.json`. Then verify that the
mounted htpasswd file exists and is not empty, without printing it. A failed
bootstrap is the usual cause. Recovered when `/v2/` answers 401.
