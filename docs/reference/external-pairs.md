# External pairs

The facts this repository must keep equal to something it does not own. For
someone changing a key, an account, a version or an identity, who needs to
know what else must change with it.

Inside the repository a fact has one home, and everything else derives from
it ([ADR-016](../decisions/016-every-fact-has-one-home.md),
[Sharing](../concepts/sharing.md)). A review in 2026-12 counted forty facts
written twice. Thirty-two became derived, single-homed or went with a removed
file, and four turned out to be consents rather than copies. Four remain,
because their other half lives across an administrative boundary that
nothing here can generate.

## The four pairs

| Fact here | Its other half | What catches a drift |
| --- | --- | --- |
| The deploy key's public half, `node_access_ci_deploy_pubkey` in the `node_access` role | the GitHub secret `CI_DEPLOY_SSH_PRIVATE` of this repository | Deploy connects to the node over SSH with that key; a mismatch fails its first task |
| The registry's push and pull accounts, hashed into zot's `registry-auth` by the deploy | the same accounts in the Infisical project `studio-ci` | the Images job logs in and publishes by digest; a pod pulls with the read-only account |
| The GitHub account id, `github.id` in `files/names.yaml` | the GitHub account itself | compare with `gh api users/jterrazz --jq .id` before changing the issuer rules; a wrong id refuses every deploy job |
| The helm version in `versions.yaml` | the helm version studio-actions packages and pulls the chart with | `tools/deliver/chart.sh check` packages the chart with the pinned tool and compares its digest with the recorded line |

The digest of a packaged chart depends on how `helm package` writes it. That
is why the last pair exists: two helm versions could disagree about one
chart, and an application would refuse a chart that is in fact the right one.

## Configuration the founder applies

The founder maintains these settings in each console. The deploy cannot
restore the private bindings. For names and scope see
[Outside the repository](../concepts/outside.md).

| What | Where | What depends on it |
| --- | --- | --- |
| The [tailnet policy](policy.md#console-controls), its private bindings and the three trust credentials | the Tailscale admin console | every deploy, every private route ([Security](../concepts/security.md)) |
| The identities `studio-host` and `studio-ci`, and the latter's GitHub OIDC subject | Infisical | the deploy, the operator, every job that reads the registry accounts ([Secrets](secrets.md)) |
| The zones, the tunnel, the four account tokens and Access | Cloudflare | public routes and every deploy; the edge rules themselves are a file |
| The external monitors and heartbeats | Better Stack | the alerts that must survive the machine ([Connect alert monitors](../guides/connect-alert-monitors.md)) |
| The **Studio** app, its bot token and its one incoming webhook | Slack | every alert message |

## Pairs inside the tree that keep a check

Two facts are still spelled twice here on purpose, each held by a test:

- The registry pull template: the manifest chart renders it from
  `files/registry-pull-template.txt`, and the admission policy
  `app-deployer-ownership` holds its own copy to compare a write against.
  Each chart's unit tests pin its side, and the admission specs submit the
  chart's rendering to the policy.
- A consent: a provider's `to` and a consumer's `consumes`, or a granted host
  and the route that asks for it. These are two signatures, not a
  duplication, and neither is ever generated from the other.
