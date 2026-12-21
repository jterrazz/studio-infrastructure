# ADR-037: Third-party tools are services, and the founder's code is an application

**Status:** Accepted
**Date:** 2026-12-15

## Context

Two third-party tools were deployed as if they were the founder's code. The model
gateway had its own repository, `studio-intelligence`, which only wrapped an
upstream binary. OpenKnowledge had one too, `openknowledge`, which only held a
Dockerfile.

For a few lines of configuration, each had a CI, a namespace, a secrets folder and
a scheduled deploy. Each also deployed under rules meant for code the founder
writes.

## Decision

Where a thing lives follows who wrote its code. Someone else's tool is a
**service**, in this repository. The founder's code is an **application**, in its
own.

| Case | Where it lives | Its image | Today |
| --- | --- | --- | --- |
| A third-party tool that publishes an image | a `kind: Service` folder in `services/`, config only | the upstream's, pinned | Kaneo, Paperclip, Grafana, OpenPanel, cli-proxy-api |
| A third-party tool with no usable image | a service folder, with `image/Dockerfile` | built and scanned here (`.github/workflows/images.yaml`), never rebuilt under a published tag | OpenKnowledge |
| The founder's code | its own repository, `kind: Application` under `.infrastructure/` | built by that repository's CI | signews-api, signews-web, jterrazz-web, spwn-web, studio-os, studio-alerts, studio-prober |

- **A service has no environments.** This repository deploys it, from `main`, in
  `<capability>-<service>`.
- **An application declares its environments** (`deploy: push` or `release`) and
  deploys itself, as its GitHub OIDC identity, into `<app>-<env>`.
- **studio-os and the prober are applications.** They are the founder's code, in
  `jterrazz/studio-os` and `jterrazz/studio-prober`. Reading the whole estate does
  not make them part of the platform: what they may read is a grant, by name
  ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
  Neither has a folder here, and neither is a capability.
- **An image built here** is named
  `registry.internal.jterrazz.com/<unit>:<upstream version>-<revision>`. Its
  manifest names the tag, and the workflow publishes it once. Deploy calls that
  workflow before it applies the platform, with the build and scan actions of
  studio-actions.

## Consequences

- **Two repositories are no longer needed.** cli-proxy-api runs upstream's image
  with its config mounted (`upstream/config.yaml`), so the `studio-intelligence`
  repository and image can go. OpenKnowledge's Dockerfile moved to
  `services/workspace/openknowledge/image/`.
- **Their scheduled deploys had to be disabled before the cutover.** Otherwise the
  old pipeline would recreate the old namespace beside the new one.
- **An upstream image runs under the chart's security context**: uid 1000, no
  privilege escalation, every capability dropped. One that cannot moves to the
  second case.
- **This repository now builds an image.** Its CI needs the registry's push account,
  and scans with the studio-actions action at the commit the workflow pins.

## Revisions

Revised 2026-12-18. Namespaces are `<capability>-<service>` and `<app>-<env>`, no application is shared, studio-os replaced the console and the portal, and a build context is `image/`.

The owner accepted it on 2026-12-15 ("accept them all").
