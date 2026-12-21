# ADR-048: The tailnet policy grants people by group and machines by tag

**Status:** Accepted
**Date:** 2026-12-18

## Context

The widest access went to the least constrained job.

Every CI job that joined the tailnet carried `tag:ci`, which reaches the node the way
the platform's own deploy does. An application's deploy job runs in a GitHub
environment, and an environment rewrites the identity (the OIDC subject) that GitHub
signs for the job. Any repository can create an environment, without a branch rule. So
the credential that trusted those subjects gave `tag:ci` to jobs that no branch rule
held.

## Decision

The tailnet policy grants people by group and machines by tag, and a deploy job gets a
narrower tag of its own.

| Tag | Carried by | May reach |
| --- | --- | --- |
| `tag:cluster` | the node | TCP 22 on `agent-mac` |
| `tag:ci` | jobs on main and on a release | TCP 22, 443 and 6443 on the node |
| `tag:ci-deploy` | jobs in a GitHub environment | TCP 6443 on the node |

- **Groups are people, tags are machines.** A person is granted as a member of a group.
  A machine is granted by its tag and owns nothing.
- **One trust credential per subject pattern**: `studio-ci-main`, `studio-ci-release`
  and `studio-ci-deploy`. Only the last issues `tag:ci-deploy`.
- **Hosts are named in the policy** (`cluster-host`, `agent-mac`, `macbook`). A grant
  never carries an address.
- **The founder edits the policy.** The
  [redacted mirror](../../src/kubernetes/policy/README.md#the-private-network) includes the grants, the
  SSH check, and tests for admins and all three tags.

## Consequences

- **A job with only `tag:ci-deploy` has no direct path to the registry, private routes
  or SSH.** It deploys through the API server, where its identity is judged again
  ([ADR-017](017-app-repositories-deploy-as-their-github-oidc-identity.md)). It can
  check itself only through public URLs or that API server.
- **The change needed a second credential.** The original one required both tags at
  registration, so a request without one failed before a node joined. After all seven
  applications had switched, the founder deleted the original and renamed its
  replacement `studio-ci-deploy`. The client ID and audience stayed the same.
- **Restoring the policy needs private values**: the login and device addresses left
  out of the public record.

## Revisions

Revised 2026-12-18 for the transition to a narrower environment credential.

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the tailnet policy the founder saved on 2026-12-18
and from the trust credentials CI joins with.
