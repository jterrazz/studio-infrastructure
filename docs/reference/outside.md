# Outside the repository

This repository can rebuild the cluster. It cannot rebuild an account. This
page lists what is set in each vendor's console, under which name and why. Read
it before touching a console, and update it in the same change.

## The rules

- **One credential, one job**, named `studio-<job>`
  ([ADR-047](../decisions/047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
- **It belongs to the account**, never to a person, where the vendor allows it.
- **Its value goes from the console to Infisical**, typed by the founder. No
  agent, chat, pull request or log sees it.
- **A signed identity is better than a stored key**, wherever it exists.
- **What the deploy can own, it owns**, and it overwrites console edits
  ([ADR-046](../decisions/046-console-state-is-converged-by-the-deploy.md)).

## Cloudflare

One Free account, three zones: `jterrazz.com`, `sig.news`, `spwn.sh`.

| Object | Owner |
| --- | --- |
| The tunnel's alias and its one rule; the two private wildcards | the deploy, role `controller_dns` |
| The firewall rules, the rate limit, the account's allow list | the deploy, from `src/kubernetes/policy/cloudflare.yaml` |
| Each public host's record | external-dns. It never deletes one |
| The zones, their TLS mode Full (Strict), the tunnel `studio-infrastructure` | the founder |
| Access: default deny. Both private wildcards stay unpublished | the founder |

Account tokens are in the account's settings, under **Account API Tokens**. A
token under a personal profile is not one of ours.

| Token | May | Infisical |
| --- | --- | --- |
| `studio-tunnel` | edit the tunnel connector | `/services/networking/cloudflared`, `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` |
| `studio-dns` | edit DNS, read zones | `/services/networking/external-dns`, `CLOUDFLARE_RECORDS_TOKEN` |
| `studio-certificates` | edit DNS, read zones | `/services/networking/cert-manager`, `CLOUDFLARE_DNS01_TOKEN` |
| `studio-security` | edit zone WAF, firewall services and account access rules, read zones | `/host`, `CLOUDFLARE_SECURITY_TOKEN` |
| `studio-mcp` | read zones, DNS, WAF, firewall and analytics | `/services/ai/agentgateway`, `CLOUDFLARE_MCP_TOKEN` |

The two DNS tokens have the same rights on purpose: one can be revoked without
stopping the other's reader. The connector itself uses a sixth credential,
`CLOUDFLARE_TUNNEL_TOKEN`, in cloudflared's folder.

## Tailscale

The tailnet is the only private way in. Its policy is edited in the console.

| From | To | Ports |
| --- | --- | --- |
| the founder (`group:admins`) | their own devices and the cluster | all |
| `tag:ci` | `tag:cluster` | 22, 443, 6443 |
| `tag:ci-deploy` | `tag:cluster` | 6443 |
| `tag:cluster` | the agents' Mac | 22 |

A CI job joins with its GitHub identity. No key is stored
([ADR-048](../decisions/048-the-tailnet-policy-grants-people-by-group-and-machines-by-tag.md)).

| Credential | Trusts this GitHub subject | Gives |
| --- | --- | --- |
| `studio-ci-main` | `repo:jterrazz/*:ref:refs/heads/main` | `tag:ci` |
| `studio-ci-release` | `repo:jterrazz/*:ref:refs/tags/v*` | `tag:ci` |
| `studio-ci-deploy` | `repo:jterrazz@18480834/*:environment:*` | `tag:ci-deploy`, with **Auth Keys Write** for that tag alone |

The node joins with an OAuth client, stored in `/host`, that gives
`tag:cluster`.

A [redacted copy](../../src/kubernetes/policy/tailscale.json) of the policy is
in this repository. **Never paste it back as is**: it holds placeholders. See
[Policy](../../src/kubernetes/policy/README.md#the-private-network).

## Infisical

A Free account. The founder alone writes values.

| Project | Environments | Read by |
| --- | --- | --- |
| `studio-infrastructure` | `prod`, `staging` | `studio-host` |
| `studio-ci` | `prod` | `studio-ci`, and `studio-host` for the registry accounts |

`studio-host` has a client id and secret, kept in three places: the Mac's
`~/.config/studio-infrastructure/.env`, this repository's Actions secrets, and
the operator's Secret. `studio-ci` stores nothing: it trusts a `jterrazz` job
on `main` or a version tag. The plan allows no role limited to a folder
([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)).

## Slack

| Object | Use |
| --- | --- |
| App **Studio**, its bot | the relay's messages, in both channels. `studio-alerts` reads `SLACK_BOT_TOKEN`, `SLACK_CHANNEL_CRITICAL` and `SLACK_CHANNEL_WARNING` in its own folder |
| App **Studio**, its one webhook | failed workflows, in `#alerts-warning`. Stored as `ALERTS_WARNING_WEBHOOK_URL` in `studio-ci` |

A second webhook would be a road nobody watches. Every contact point and route in Grafana calls the relay, on port 8080.

To test the webhook, run the **Warn** workflow of studio-actions on `main` with its test box checked. One message marked `[TEST]` must arrive.

## Better Stack

It is the only watcher that survives the machine. It writes to `#alerts-critical` through its own Slack app, invited in that channel, and to
the founder by email, at the first step and without delay. **Email is what still works when Slack does not.** There is no quiet hour and no
maintenance window. The token `studio-mcp` serves the MCP gateway: it can write, and the gateway allows reads and three incident actions.

### The five monitors

In [Monitors](https://betterstack.com/docs/uptime/uptime-monitor/): `GET` every three
minutes, expect 200, validate TLS, follow no redirect, confirm at once.

| Name | URL | Body must contain |
| --- | --- | --- |
| Studio health | `https://health.jterrazz.com/healthz` | `"status":"ok"` |
| Signews API | `https://signews.jterrazz.com/api/ready` | |
| Signews web | `https://sig.news/` | |
| Portfolio | `https://www.jterrazz.com/` | |
| Public site | `https://spwn.sh/` | |

`signews-next.jterrazz.com` has no monitor on purpose: it serves an App Store build that
is being replaced.

### The two heartbeats

In [Heartbeats](https://betterstack.com/docs/uptime/cron-and-heartbeat-monitor/), with
email and Slack enabled:

| Name | Expects a sign | Grace | Its address goes to |
| --- | --- | --- | --- |
| **Alerting** | every 5 minutes | 15 minutes | Infisical, `studio-infrastructure`, `prod`, `/applications/studio-alerts`, key `HEARTBEAT_URL`. Then restart `studio-alerts` |
| **Infrastructure** | every 24 hours | 2 hours | this repository's Actions secret `WATCH_HEARTBEAT_URL` |

A heartbeat's address is a secret: whoever has it can fake a sign of life. Never put it in
a chat, a pull request or a log.

Then check that each receives a real sign:

- **Alerting**: the relay's log says `Alerting heartbeat` with `accepted` true.
- **Infrastructure**: run **Watch** on `main` with `renew_heartbeat` enabled, and check
  that **Renew Infrastructure** passed. This hides a missed schedule, so also check the
  next scheduled run.

### Test the whole road

Send one test alert of each severity: each must arrive once, in its channel, and turn green
with a reply in its thread.

Then, in an authorised rehearsal, break one thing at a time: stop the relay, cut the
cluster's DNS, revoke Slack, stop the metrics, remove the watchdog. Each time, the
**Alerting** signs must stop, an email must arrive, and recovery must follow a real sign.
Record times and results, never an address.

| Symptom | Cause and gesture |
| --- | --- |
| A monitor is red on a redirect | the host answers 301 or 308. Compare the URL with the unit's route before you loosen the monitor |
| Studio health blinks during a prober release | the prober has no result during its first minute. If it repeats, it is a real problem |
| A new heartbeat never arrives | the relay started before its secret existed: restart it. Or Grafana still has the old policy |
| Email arrives, Slack does not | the app is not in the channel, or that monitor is not in the integration |

The former status page name, `status.jterrazz.com`, is retired and must not resolve.

## GitHub

- **Actions secrets** of this repository, four: `CI_DEPLOY_SSH_PRIVATE`,
  `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET`, `WATCH_HEARTBEAT_URL`.
  Application repositories need none to deploy.
- **Branch protection** on `main`, here, in studio-actions and in studio-alerts,
  requires the checks to pass. Here it also refuses a force push, and
  administrators are exempt. It is the classic kind, under Settings, Branches;
  the Rulesets page is empty.
- **The deploy job has no environment**, on purpose: one would change the
  identity Tailscale trusts.
- **Renovate is off here** and on in the application repositories. Upgrades
  move in tested groups ([Develop](../guides/develop.md#versions)).
- **OpenKnowledge's token** may only read and write the contents of
  `jterrazz/studio-knowledge`.
- **The mobile design kit** is a private action shared inside the account.
  Review who can read a repository before letting it use the kit.

### The GitHub App

`jterrazz-studio-ci` starts the runners of private repositories
([Operate](../guides/operate.md#ci-runners)). It is installed on all repositories.

| Permission | For |
| --- | --- |
| Metadata, read | finding the repositories |
| Actions, read | finding queued jobs |
| Administration, read and write | registering a runner and removing it |
| Plan, read, for the user | the monthly usage |

The last one needs **Enable Device Flow** and **Expire user authorization
tokens** on in the App's settings. Its key stays on the agents' Mac. If it is
lost, make a new one.

Because this App can register runners, no workflow may sign an installation
token with it.

## The machines

- **Two Macs.** One hosts the cluster, the other the CI runners and the VM where
  the agents run. The tailnet policy calls them `cluster-host` and `agent-mac`.
- **Power is not protected.** An undervoltage on 15 December 2026 stopped
  everything for 22 minutes, databases open. A UPS must also power the router
  and tell macOS to shut down in time.
- **No automatic offsite backup** ([Data](../concepts/data.md#what-can-go-wrong)).

## Pairs to keep equal

Half of each fact below is here and half is elsewhere, so nothing can generate
one from the other.

| Here | Elsewhere | What catches a drift |
| --- | --- | --- |
| `node_access_ci_deploy_pubkey` | the GitHub secret `CI_DEPLOY_SSH_PRIVATE` | the deploy's first task fails |
| the registry accounts, hashed at each deploy | `studio-ci` in Infisical | the Images job cannot log in |
| `github.id` in `names.yaml` | the GitHub account | nothing before every deploy is refused: compare with `gh api users/jterrazz --jq .id` |
| the helm version in `versions.yaml` | the one studio-actions uses | `tools/deliver/chart.sh check`: two versions could give one chart two digests |
| the InfisicalSecret schema kept for tests | the operator's own | nothing: refresh it with the operator |

## What was rejected

- **Pulumi or Terraform for the consoles.** Their state file describes what the
  vendor's API already knows, and once outlived the server it described.
- **One Cloudflare token for everything.** A leak in one reader would be a leak
  of the tunnel, the records and the filters.
