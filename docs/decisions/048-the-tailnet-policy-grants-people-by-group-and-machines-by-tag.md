# ADR-048: The tailnet policy grants people by group and machines by tag

**Status:** Accepted
**Date:** 2026-12-18

## Context

Every CI job that joined the tailnet carried `tag:ci`, which reaches the
node the way the platform's own deploy does. An application's deploy job
runs in a GitHub environment, and an environment rewrites the job's OIDC
subject. Any repository can create an environment, without a branch rule. So
the credential that trusted environment subjects handed the widest tag to
the least constrained job.

## Decision

- **Groups are people, tags are machines.** A person is granted as a member
  of a group. A machine is granted by its tag and owns nothing.
- **Three tags.** The node (`tag:cluster`) can reach only TCP 22 on
  `agent-mac`. Main and release jobs (`tag:ci`) can reach only TCP 22,
  443 and 6443 on the node. Environment jobs receive `tag:ci-deploy`
  alone for TCP 6443 on the node.
- **One trust credential per subject pattern**: `studio-ci-main`,
  `studio-ci-release` and `studio-ci-deploy`. Only the last issues
  `tag:ci-deploy`.
- **Hosts are named** in the policy (`cluster-host`, `agent-mac`,
  `macbook`); a grant never carries an address.
- **The founder edits the policy.** The [redacted mirror](../reference/policy.md#console-controls)
  includes the grants, SSH check and tests for admins and all three tags.

## Consequences

- A job with only `tag:ci-deploy` has no direct tailnet path to the
  registry, private routes or SSH. It
  deploys through the API server, where its identity is judged again
  ([ADR-017](017-app-repositories-deploy-as-their-github-oidc-identity.md)).
- Such a job can only check itself through public URLs or the
  API server.
- The original credential required both tags at registration. Removing
  one from the request failed before a node joined. After all seven applications switched,
  the founder deleted the original credential and renamed its replacement
  to `studio-ci-deploy`. The client ID and audience stayed the same.
- Restoring the policy needs the private login and device addresses
  omitted from the public record.

## Revisions

Revised 2026-12-18 for the transition to a narrower environment credential.

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the tailnet policy the founder saved on 2026-12-18
and from the trust credentials CI joins with.
