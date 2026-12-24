# Registry

The private store of container images. Every deploy of an application puts its image here, and the machine takes it
from here.

It is at `registry.internal.jterrazz.com`. It also holds the images this repository builds and the published versions
of the [`manifest` chart](../../../charts/manifest/README.md). The software is [Zot](https://zotregistry.dev).

## Why it is here

The images stay on the machine that runs them. They are never public, and nobody can limit how often they are pulled.
Building them still needs the internet.

It is Zot because Zot deletes what nothing uses any more. The previous registry never did: on 23 September 2026 it held
14 GB for ten tags. A month later Zot did the same work with 1.2 GB
([ADR-014](../../../../../docs/decisions/014-the-registry-collects-its-own-garbage.md)).

## How it works

```text
 an application's CI   this repository
        │ image              │ chart
   ┌────┴────────────────────┴───┐
   │             Zot             │
   └──────────────┬──────────────┘
                  │ read only
              the machine
                  │
                 pods
```

- **A deploy names an image by its digest**, a hash of its content. What was tested is what runs.
- **One account writes, another only reads.** The machine pulls with the second. The first has two names, `deploy` and
  `deploy-next`, so that it can be replaced without stopping deploys.
- **A published chart version is final.** It can be created and read, never changed or deleted, so what an application
  pins cannot move.
- **Cleaning is automatic**, every 6 hours. An image goes 24 hours after it loses its last tag.

## Its limits

- **Nothing is readable without an account.** `/v2/` answers 401, and the machine relies on that answer to sign in.
- **It is not backed up.** Every image can be rebuilt from its repository, and a copy would add 3 GB each night. After a
  loss, rebuild every image and publish the chart again.
- **Nothing removes a whole abandoned repository.** That is done by hand.

## What was rejected

- **A public registry.** Every deploy would depend on it, with pull limits, and the images would leave the machine.
- **Another hostname.** `registry` names the role, not the software. Every image reference in every repository contains
  it, so it is never renamed.
- **A tight memory limit.** Large layers slow it until the upload times out. The limit is 512Mi.

## What can go wrong

- **No pod can pull (`ImagePullBackOff`).** On the node, the registry's name must resolve to a private network address,
  `100.x`. The check [`images-pullable`](../../../host/README.md#images-pullable) sees the result.
- **CI cannot reach it, though it is healthy.** On 16 December 2026 a slow network on CI's side failed a deploy. The
  cluster cannot see that path, but the workflow reports its own failure. Do not retry a release until the registry can
  be reached.
- **An image without a tag lives 24 hours.** It matters in one case: a deploy stops between two environments, and a pod
  of the old one restarts a day later on a machine that no longer has the image. Deploy the application again.
- **A long push or pull is cut.** Zot stops any transfer after 60 seconds unless `readTimeout` and `writeTimeout` say
  otherwise, and a busy CI machine needs longer. Both are 10 minutes, and
  [Traefik](../../networking/traefik/README.md) must allow the same.

## Not in code

- **The accounts** are two pairs in the Infisical project `studio-ci`: `REGISTRY_PUSH_*` and `REGISTRY_PULL_*`. The
  `platform_bootstrap` role hashes them into the Secret `registry-auth`. To change them:
  [Rotate a credential](../../../../../docs/guides/rotate-a-credential.md).
- **The data** is in `/srv/studio/volumes/services/registry/zot/data`.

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
