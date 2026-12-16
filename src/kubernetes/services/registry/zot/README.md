# Registry

`registry.internal.jterrazz.com`, the in-house OCI registry (Zot): every application's
image, the images this repository builds, and the published `manifest` chart. It is for
whoever asks where a deploy pushes and where a pod pulls. Private on the tailnet; the
node's containerd pulls from it by the same name.

## Why it is here

Images and the chart stay on the machine that runs them: no third-party pull limit, no
public exposure, and a local source for pulls. CI and upstream images still need the internet. It is Zot
because Zot collects its own garbage, which the previous registry never did
([ADR-014](../../../../../docs/decisions/014-the-registry-collects-its-own-garbage.md)).

## How it works

```mermaid
flowchart LR
  CI["Application CI<br/>GitHub runner on the tailnet"] -->|"push image, by digest"| Z["Zot<br/>registry.internal"]
  INFRA["This repository's Main workflow"] -->|"publish charts/manifest, once per version"| Z
  CI -->|"helm pull the pinned chart"| Z

  Z -->|"pull, read-only account"| K["containerd on the node"]
  K --> P["Pods"]
  SCI["Infisical project studio-ci"] -->|"push pair"| CI
  SCI -->|"pull pair"| PS["registry-credentials<br/>in each namespace"]
```

- **Two accounts.** The push account, under its two rotation names `deploy` and
  `deploy-next`, writes. Every other authenticated user reads, kubelet included: the
  read-only pair is the pull Secret in namespaces that need it.
- **`charts/**` is read and create, never update or delete**: a published chart version
  is final, so the version an application pins cannot change under it.
- **Garbage collection is built in**: every 6 hours, and an untagged manifest goes 24
  hours after it loses its tag, with its attestations.
- **Every deploy is by digest**, so a running workload may reference a manifest that no
  longer carries a tag.

## Boundaries

- Anonymous gets nothing: `/v2/` answers 401, and containerd relies on that challenge.
- It does not stop one repository pushing over another's image: one push account serves
  them all (TODO.md, the founder's configuration).
- Its volume is `backup: none`: every image is rebuilt from its repository, and 3 GB of
  compressed layers a night would buy nothing. A lost volume means rebuilding every image
  and republishing the chart.

## What was rejected

- **distribution**, the previous registry: it never deletes on its own. On 2026-09-23 it
  held 796 manifests for 10 tags and 14 GB of blobs, and collecting needed a CronJob, a
  cache flag, a read-only guard and an alert. Zot replaced all four on 2026-10-24, at
  1.2 GB.
- **A public registry** (GHCR for the applications): pull limits, a public dependency in
  every deploy, and images leaving the machine.
- **Renaming the host.** `registry` already names the contract, not the software, and
  every image reference of every repository holds it. It is the one host that is never
  renamed.
- **A tight memory limit**: it thrashes Go's garbage collector on large blobs until
  buildkit's upload times out. The limit is 512Mi.

## What can go wrong

- **A fleet-wide `ImagePullBackOff`.** On the node the registry must resolve to a tailnet
  (100.x) address; the check `images-pullable` of [host](../../../host/README.md) sees the
  consequence.
- **Unreachable from CI while healthy here.** A runner's network delay made a deploy red
  on 2026-12-16 with the registry itself fine. The cluster cannot see that path; the
  workflow's own failure notice does. Avoid retrying a release while it is unreachable.
- **A digest that lost its tag lives 24 hours.** It only bites if a deploy fails between
  two environments and a pod of the stale one restarts a day later with the image gone
  from the node's cache: redeploy the application.
- **A long layer push** needs Traefik's 10-minute read timeout
  ([Traefik](../../networking/traefik/README.md)).

## Not in code

- `registry-auth`, the htpasswd, is written by the `bootstrap` role, which hashes the two
  pairs it reads from Infisical `studio-ci`: `REGISTRY_PUSH_*` and `REGISTRY_PULL_*` (the
  push pair was `DOCKER_REGISTRY_*` until 2026-12-16). Rotating them is
  [Rotate a credential](../../../../../docs/guides/rotate-a-credential.md).
- The data directory is `/srv/studio/volumes/services/registry/zot/data`.
- Stale repositories of renamed or archived applications were removed by hand on
  2026-12-16; nothing prunes a whole repository automatically.

## Alerts

The registry blocks deploys and restarts, not visitors, so nothing here is critical.

### registry-ready

Why: an unready registry blocks every deploy and every pod restart that needs a pull, while running pods keep serving. A warning: nobody outside is affected yet.

Respond: check the pod, its volume's free space and its log. Recovered when `/readyz`
answers and one image pull succeeds on the node.

### api-requires-auth

Why: a 200 on `/v2/` would mean anonymous reads of every image. A security invariant shown as a detail in Studio OS, also proved daily from a runner by Watch.

Respond: check the access policy in `config.json` and verify that the mounted htpasswd exists and is non-empty without printing it. An empty or missing
htpasswd is the usual cause after a failed bootstrap.
