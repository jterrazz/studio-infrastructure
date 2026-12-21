# ADR-021: The deploy is tested by running it on a throwaway k3d cluster

**Status:** Accepted
**Date:** 2026-10-24

## Context

Checks on the tree read the deploy's code; none runs it. On 2026-10-24 a change
to the `roleRef` of Grafana's ClusterRoleBinding, a field that cannot change,
passed every check and left the `grafana` release failed on the real cluster.

Other failures are just as invisible until something is applied: a refusal by Pod
Security or the ownership policy, a schema the live API server rejects, a task
that breaks when it runs twice.

## Decision

Before a change can deploy, CI runs the real deploy on a throwaway k3d cluster:
first from the base tree, then from the change on top of it.

The `Upgrade test` job of `check.yaml` creates the cluster at production's k3s
version, read from `versions.yaml`, and runs `platform.yml` twice. The base is the
pull request's base, the commit before a push, or a `base` given by hand; `HEAD`
tests a second run of the same tree. Each run ends on the play's own check that no
release is failed.

- **It uses the deploy's code, not a copy.** `src/ansible/inventories/k3d.yml`
  points the play at the throwaway cluster. The job copies that file into the base
  checkout, which may predate it, while variables still come from each tree.
- **Nothing leaves the runner.** Secrets are dummies passed as extra variables,
  which makes `roles/controller_secrets` skip itself. The `cloudflare` tag is
  skipped, since it reaches the real zone.
- **The cluster and admission tests run there** (`make rehearse`). They pretend to
  be applications and write, which needs a cluster nobody depends on.
- **It proves that releases apply, not that pods start.** Without real secrets
  most workloads wait forever, so `platform_helm_wait: false` stops Helm from
  waiting. cert-manager and the Infisical operator wait regardless, since later
  passes need their webhooks. Starting is proved by the live tests, on the real
  cluster.
- **The runner installs `kubernetes==30.1.0`**, the version Debian gives the node
  as `python3-kubernetes`, because the play's Kubernetes modules run on the runner
  here.

## Consequences

- A failure that appears only on an upgrade stops the deploy: in `main.yaml`,
  Deploy `needs` Check, this test included, for the same commit.
- Each change to `src/ansible/` or `src/kubernetes/` costs one k3d cluster's worth
  of runner time.
- It cannot see a pod that crash-loops or a route that no longer answers. The live
  tests do ([Test](../guides/test.md#the-rehearsed-deploy)).

## Revisions

Revised 2026-12-16: the test is a job of `check.yaml`, reads the k3s pin from `versions.yaml`, runs the admission specs, and gates Deploy through `needs` in `main.yaml`.

Revised 2026-10-25: the deploy waits for this test and Validate.

Written 2026-10-24 from the comments in `.github/workflows/upgrade-test.yaml`
(commits c0d1f87 and eabdd15) that this record replaces.
