# ADR-037: Third-party tools are services, and the founder's code is an application

**Status:** Accepted
**Date:** 2026-12-15

## Context

Two third-party tools were deployed as if they were the founder's code: the
model gateway lived in a repository of its own, `studio-intelligence`, which
only wrapped an upstream binary, and OpenKnowledge in `openknowledge`, which
only held a Dockerfile. Each had a CI, a namespace, a secrets folder and a
deploy cron for a few lines of configuration, and each deployed through the
app chart under the rules meant for code the founder writes.

## Decision

Revised 2026-12-18.

Where a thing lives follows who wrote its code:

| Case                                    | Where it lives                                         | Its image                                                | Today                                   |
| --------------------------------------- | ------------------------------------------------------ | -------------------------------------------------------- | --------------------------------------- |
| A third-party tool that publishes an image | a `kind: Service` folder in `services/`, config only | the upstream's, pinned                                   | Kaneo, Paperclip, Grafana, OpenPanel, cli-proxy-api |
| A third-party tool with no usable image | a Service folder, with `image/Dockerfile`             | built and scanned here (`.github/workflows/images.yaml`), never rebuilt under a published tag | OpenKnowledge                           |
| The founder's code                      | its own repository, `kind: Application` under `.infrastructure/` | built by that repository's CI                            | signews-api, signews-web, jterrazz-web, spwn-web, studio-os, studio-alerts, studio-prober |

- **A Service has no environments**: it is deployed by this repository, from
  `main`, in `<capability>-<service>`. An Application declares its environments
  (`deploy: push` or `release`) and deploys itself as its GitHub OIDC
  identity, into `<app>-<env>`.
- **studio-os and the prober are Applications.** They are the founder's code,
  in `jterrazz/studio-os` and `jterrazz/studio-prober`. Being readers of the
  whole estate does not make them part of the platform: what they may read is
  a grant, by name ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
  Neither has a folder of its own in this repository, and neither is a
  capability.
- **An image built here** is named `registry.internal.jterrazz.com/<unit>:<upstream version>-<revision>`;
  its manifest names the tag, the workflow publishes it once, and Deploy calls
  that workflow before it applies the platform. It reuses studio-actions'
  build and scan actions.

## Consequences

- cli-proxy-api runs upstream's image with its config mounted
  (`upstream/config.yaml`); the `studio-intelligence` repository and image are
  no longer needed. OpenKnowledge's Dockerfile moved to
  `services/workspace/openknowledge/image/`.
- Both repositories' scheduled deploys must be disabled before their units
  are cut over, or their old pipeline recreates the old namespace beside the
  new one.
- An upstream image runs under the chart's security context (uid 1000, no
  privilege escalation, every capability dropped); one that cannot moves to the second case.
- This repository now builds an image, so it needs the registry's push
  account in CI, and scans with studio-actions' own action at the commit the
  workflow pins.

## Revisions

Revised 2026-12-18. Namespaces are `<capability>-<service>` and `<app>-<env>`, no application is shared, studio-os replaced the console and the portal, and a build context is `image/`.

The owner accepted it on 2026-12-15 ("accept them all").
