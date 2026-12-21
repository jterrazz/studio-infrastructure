# ADR-046: Console state is converged by the deploy, with no provisioning tool

**Status:** Accepted
**Date:** 2026-12-18

## Context

The Cloudflare account held rules nobody could review.

- The tunnel's catch-all and its alias were kept by hand.
- The edge filters were a list of requested settings that the founder applied in each
  zone.
- Two account-wide IP allow rules bypassed every filter, with no note saying why.

A change left no diff, and a mistake no trace.

The usual answer is a provisioning tool. This estate had tried two, Terraform then
Pulumi. Each kept a state file about a target that no longer existed, and their
records still claimed an owner years later
([ADR-004](004-one-orbstack-vm-is-the-only-target.md)). The vendor's API already says
what exists.

## Decision

The platform's deploy keeps Cloudflare's settings equal to the files in this
repository, with Ansible and no provisioning tool.

- **The API is the state.** The deploy reads it, compares it with the file and writes
  the difference. There is no state file and no second tool. The
  [edge preview](../../src/kubernetes/policy/README.md#the-edge) shows rule changes before a write.
- **It covers** the wildcards from `dns.yml`, the tunnel's alias and catch-all from
  `controller_dns`, and the firewall rule, rate limit and account IP allow list from
  `src/kubernetes/policy/cloudflare.yaml`.
- **The tree wins.** A console edit to an object the tree owns is removed at the next
  deploy. An object the tree does not own is left alone.
- **The founder manages identity and trust in each console**: accounts, zones,
  members, tokens, the tailnet policy and Access.
  [Outside the repository](../reference/outside.md) lists them, each with its name and
  its reason.
- **Pulumi and Terraform do not come back**, for the consoles or for the machine.
  Pulumi's tools and local state were removed from both Macs on 2026-12-18.

## Consequences

- **An edge rule is reviewed in a pull request** and applied by the pipeline that
  applies everything else.
- **The deploy needs one credential per job at the vendor**
  ([ADR-047](047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
- **The account's IP allow list is declared empty.** Nothing in the estate used the
  two rules it held.
- **A mistake in the policy file reaches every public zone in one deploy.** Reverting
  the file and deploying is the rollback.
- **The tailnet policy and Access stay the founder's.** Both decide who may reach the
  deploy itself.

## Revisions

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the founder's decisions of 2026-12-17 and 2026-12-18
and from the roles that implement them.
