# ADR-046: Console state is converged by the deploy, with no provisioning tool

**Status:** Accepted
**Date:** 2026-12-18

## Context

The Cloudflare account held rules nobody could review. The tunnel's
catch-all and its alias were kept by hand, the edge filters were a list of
requested settings the founder applied in each zone, and two account-wide IP
allow rules bypassed every filter without a note saying why. A change left
no diff and a mistake no trace.

The usual answer is a provisioning tool. This estate already tried it:
Terraform, then Pulumi, kept a state file about a target that no longer
existed, and their records still claimed an owner years later
([ADR-004](004-one-orbstack-vm-is-the-only-target.md)). The vendor's API
already says what exists.

## Decision

- **The founder manages identity and trust** in each console, including
  accounts, zones, members, tokens, the tailnet policy and Access.
  [Outside the repository](../reference/outside.md) lists manual exceptions.
- **The platform deploy reconciles Cloudflare settings.** The existing Ansible controller
  reads the vendor's API, compares with the file and writes the difference:
  the wildcards from `dns.yml`, the tunnel alias and catch-all from
  `controller_dns`, and the custom firewall, rate limit and account IP
  allow list from `src/kubernetes/policy/cloudflare.yaml`.
- **No state file and no second tool.** The API is the state. The [edge preview](../guides/check-the-edge.md)
  shows rule changes before a write.
- **The tree wins.** A console edit to an owned object is removed at the
  next deploy. An object the tree does not own is left alone.
- **Pulumi and Terraform are not brought back**, for the consoles or for the
  machine. Pulumi's tools and local state were removed from both Macs on
  2026-12-18.
- **What stays outside is written** in
  [Outside the repository](../reference/outside.md), with its name and its
  reason.

## Consequences

- An edge rule is reviewed in a pull request and applied by the pipeline
  that applies everything else.
- The deploy needs a credential per vendor job
  ([ADR-047](047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
- The account's IP allow list is declared empty: nothing in the estate
  used the two rules it held.
- A mistake in the policy file reaches every public zone in one deploy.
  Reverting the file and deploying is the rollback.
- The tailnet policy and Access are not converged. Both decide who may reach
  the deploy itself, and stay the founder's.

## Revisions

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the founder's decisions of 2026-12-17 and 2026-12-18
and from the roles that implement them.
