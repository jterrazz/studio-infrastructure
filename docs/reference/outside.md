# Outside the repository

This repository can rebuild the cluster. It cannot rebuild an account. Here is what is set
by hand in each vendor's console, under which name, and why.

Read it before you touch a console, and update it in the same change.

## Five rules

- **One credential, one job**, named `studio-<job>`. A leak then costs one thing
  ([ADR-047](../decisions/047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
- **It belongs to the account**, never to a person, where the vendor allows it.
- **Its value goes from the console to Infisical**, typed by the maintainer. No agent, chat,
  pull request or log sees it.
- **A signed identity beats a stored key**, wherever the vendor accepts one.
- **What the deploy can own, it owns**, and it overwrites edits made in the console
  ([ADR-046](../decisions/046-console-state-is-converged-by-the-deploy.md)).

## Cloudflare

One Free account, three zones: `jterrazz.com`, `sig.news`, `spwn.sh`.

| Object | Owner |
| --- | --- |
| The tunnel's alias and its one rule; the two private wildcards | the deploy, role `controller_dns` |
| The firewall rules, the rate limit, the account's allow list | the deploy, from [`cloudflare.yaml`](../../src/kubernetes/policy/README.md#the-edge) |
| Each public host's record | external-dns, which never deletes one |
| The zones, TLS mode Full (Strict), the tunnel `studio-infrastructure` | the maintainer |
| Access: denies by default. Both private wildcards stay unpublished | the maintainer |

Tokens are in the account's settings, under **Account API Tokens**. One found under a
personal profile is not ours.

| Token | May | Key in Infisical |
| --- | --- | --- |
| `studio-tunnel` | edit the tunnel connector | `CLOUDFLARE_TUNNEL_ADMIN_TOKEN`, cloudflared |
| `studio-dns` | edit DNS, read zones | `CLOUDFLARE_RECORDS_TOKEN`, external-dns |
| `studio-certificates` | edit DNS, read zones | `CLOUDFLARE_DNS01_TOKEN`, cert-manager |
| `studio-security` | edit zone WAF, firewall services and account access rules, read zones | `CLOUDFLARE_SECURITY_TOKEN`, `/host` |
| `studio-mcp` | read zones, DNS, WAF, firewall and analytics | `CLOUDFLARE_MCP_TOKEN`, agentgateway |

The two DNS tokens have the same rights on purpose: one can be revoked while the other's
reader keeps working. The tunnel itself runs with a sixth credential,
`CLOUDFLARE_TUNNEL_TOKEN`, in cloudflared's folder.

## Tailscale

The tailnet is the only private way in. The maintainer edits its policy in the console, and a
[redacted copy](../../src/kubernetes/policy/README.md#the-private-network) is here for
reviewers.

| From | To | Ports |
| --- | --- | --- |
| administrators (`group:admins`) | their own devices and the cluster | all |
| `tag:ci`, a job on `main` or a release | `tag:cluster` | 22, 443, 6443 |
| `tag:ci-deploy`, an application's deploy | `tag:cluster` | 6443 |
| `tag:cluster` | the agents' Mac | 22 |

A CI job joins with its GitHub identity, so no key is stored
([ADR-048](../decisions/048-the-tailnet-policy-grants-people-by-group-and-machines-by-tag.md)).

| Credential | Trusts this GitHub subject | Gives |
| --- | --- | --- |
| `studio-ci-main` | `repo:jterrazz/*:ref:refs/heads/main` | `tag:ci` |
| `studio-ci-release` | `repo:jterrazz/*:ref:refs/tags/v*` | `tag:ci` |
| `studio-ci-deploy` | `repo:jterrazz@18480834/*:environment:*` | `tag:ci-deploy`, with **Auth Keys Write** for that tag alone |

The node joins with an OAuth client that gives `tag:cluster`. Its pair is in `/host`.

## Infisical

A Free account. Only the maintainer writes values.

| Project | Environments | Read by |
| --- | --- | --- |
| `studio-infrastructure` | `prod`, `staging` | `studio-host`: the deploy and the operator |
| `studio-ci` | `prod` | `studio-ci`: GitHub jobs. `studio-host`, for the registry accounts |

`studio-host` signs in with a client id and secret. `studio-ci` stores nothing: it trusts a
job of this GitHub account, on `main` or a version tag. How a secret travels is in
[Security](../concepts/security.md#secrets).

## Slack

One app, **Studio**.

| Part | Use | Stored |
| --- | --- | --- |
| Its bot | every alert, in both channels | `SLACK_BOT_TOKEN`, `SLACK_CHANNEL_CRITICAL`, `SLACK_CHANNEL_WARNING`, for `studio-alerts` |
| Its one webhook | failed workflows, in `#alerts-warning` | `ALERTS_WARNING_WEBHOOK_URL`, in `studio-ci` |

Do not add a second webhook: it would be a road nobody watches. Grafana sends everything to
`studio-alerts`.

To test the webhook, run the **Warn** workflow of studio-actions on `main` with its test box
checked. One message marked `[TEST]` must arrive.

## Better Stack

The only watcher that survives the machine. It writes to `#alerts-critical` through its own
Slack app, invited in that channel, and to the maintainer by email, at once and at any hour.
**Email is what still works when Slack does not.** There is no maintenance window.

The token `studio-mcp` serves the MCP gateway. It can write, and the gateway allows reads and
three incident actions.

### The five monitors

In [Monitors](https://betterstack.com/docs/uptime/uptime-monitor/): `GET` every three
minutes, expect 200, validate TLS, follow no redirect, confirm at once.

| Name | URL |
| --- | --- |
| Studio health | `https://health.jterrazz.com/healthz`, whose body must contain `"status":"ok"` |
| Signews API | `https://signews.jterrazz.com/api/ready` |
| Signews web | `https://sig.news/` |
| Portfolio | `https://www.jterrazz.com/` |
| Public site | `https://spwn.sh/` |

`signews-next.jterrazz.com` has no monitor on purpose: it serves an App Store build that is
being replaced.

### The two heartbeats

A heartbeat expects a sign of life and writes when it stops. In
[Heartbeats](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor/), with email and
Slack enabled:

| Name | Expects a sign | Grace | Its address goes to |
| --- | --- | --- | --- |
| **Alerting** | every 5 minutes | 15 minutes | Infisical, `studio-infrastructure`, `prod`, `/applications/studio-alerts`, key `HEARTBEAT_URL`. Then restart `studio-alerts` |
| **Infrastructure** | every 24 hours | 2 hours | this repository's Actions secret `WATCH_HEARTBEAT_URL` |

The address is a secret: whoever has it can fake a sign of life. Keep it out of any chat,
pull request or log. Then check that each one receives a real sign:

- **Alerting**: the relay's log says `Alerting heartbeat` with `accepted` true.
- **Infrastructure**: run **Watch** on `main` with `renew_heartbeat` enabled, and check that
  **Renew Infrastructure** passed. A manual run hides a missed schedule, so also check the
  next scheduled one.

### Test the whole road

1. **Send one test alert of each severity.** Each arrives once, in its channel, then turns
   green with a reply in its thread.
2. **In an authorised rehearsal, break one thing at a time**: stop the relay, cut the
   cluster's DNS, revoke Slack, stop the metrics, remove the watchdog. Each time the
   **Alerting** signs must stop, an email must arrive, and recovery must follow a real sign.
3. **Record times and results**, never an address.

| Symptom | Cause and action |
| --- | --- |
| A monitor is red on a redirect | the host answers 301 or 308. Compare the URL with the unit's route before you loosen the monitor |
| Studio health blinks during a prober release | the prober has no result during its first minute. If it repeats, it is a real problem |
| A new heartbeat never arrives | the relay started before its secret existed: restart it. Or Grafana still has the old policy |
| Email arrives, Slack does not | the app is not in the channel, or that monitor is not in the integration |

The former status page name, `status.jterrazz.com`, is retired and must not resolve.

## GitHub

- **Actions secrets**: four here, none in the applications
  ([what GitHub stores](../concepts/security.md#what-github-stores)).
- **Branch protection** on `main`, here, in studio-actions and in studio-alerts, requires the
  checks to pass. Here it also refuses a force push. It is the classic kind, under Settings,
  Branches; the Rulesets page is empty.
- **The deploy job has no environment**, on purpose: one would change the identity Tailscale
  trusts.
- **Renovate is off here** and on in the application repositories. Upgrades move in tested
  groups ([Develop](../guides/develop.md#versions)).
- **OpenKnowledge's token** reads and writes the contents of one repository, nothing else.
- **A GitHub App** starts the runners of private repositories. Its rights and its key are
  documented privately.

## The machines

- **Two Macs.** One hosts the cluster. The other runs the CI jobs of private repositories and
  the virtual machine where the agents work. The tailnet policy calls them `cluster-host` and
  `agent-mac`.
- **One site.** A power cut stops everything, and only the outside monitor can say so.
- **No automatic offsite backup yet** ([Data](../concepts/data.md#what-can-go-wrong)).

## Pairs to keep equal

Half of each fact below is here and half is elsewhere, so nothing can generate one from the
other.

| Here | Elsewhere | What catches a drift |
| --- | --- | --- |
| `node_access_ci_deploy_pubkey` | the GitHub secret `CI_DEPLOY_SSH_PRIVATE` | the deploy's first task fails |
| the registry accounts, hashed at each deploy | `studio-ci` in Infisical | the Images job cannot log in |
| `github.id` in `names.yaml` | the GitHub account | nothing, until every deploy is refused: compare with `gh api users/jterrazz --jq .id` |
| the helm version in `versions.yaml` | the one studio-actions uses | `tools/deliver/chart.sh check`: two versions could give one chart two digests |
| the InfisicalSecret schema kept for tests | the operator's own | nothing: refresh it with the operator |

## What was rejected

- **Pulumi or Terraform for the consoles.** Their state file describes what the vendor's API
  already knows, and once outlived the server it described.
- **One Cloudflare token for everything.** A leak in one reader would be a leak of the tunnel,
  the records and the filters.
