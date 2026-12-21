# Secrets

Every secret the platform uses: its name, where it lives and who reads it. No value is
in this repository. Why the tree has this shape is [Secrets](../concepts/secrets.md), and
replacing one is [Rotate a credential](../guides/rotate-a-credential.md).

Sources: the manifests under `src/kubernetes/`, and
[`deploy-secrets.yml`](../../src/ansible/inventories/group_vars/all/deploy-secrets.yml).
Run `make -s generate VIEW=secrets` to list each key beside its reader.

## Where they live

Infisical holds two projects.

| Project | Folder | Holds | Environments |
| --- | --- | --- | --- |
| `studio-infrastructure` | `/host` | what no single unit owns: the network join, the edge rules, the backups' key | `prod` |
| | `/services/<capability>/<service>` | one service's keys | `prod` |
| | `/applications/<app>` | one application's keys | each one it deploys to |
| `studio-ci` | `/` | the registry accounts, the CI warning webhook | `prod` |

A unit never writes its folder. The chart derives it from the unit's name, and admission
refuses an application that asks for another. Moving a unit moves its folder.

`studio-ci` is a separate project because its reader comes from outside: any `jterrazz`
job on `main` or a `v*` tag may read the whole of it, signing inputs under `/spwn`
included.

## Read by a unit

The chart asks the Infisical operator for one Secret per unit, `<unit>-secrets`. Each
workload receives only the keys it lists. A missing key stops the pod, rather than
arriving empty.

- **A service** gets the keys it declares.
- **An application** gets its whole folder, since the folder is its own.
- **A unit whose image is in the registry** gets a second Secret,
  `registry-credentials`, with the read-only account.

Some keys need more than the list can say:

| Unit | Note |
| --- | --- |
| `zot` | mounts `registry-auth`, which the deploy writes. The operator does not |
| `agentgateway` | holds only the hash of its interface's password ([where the password is](../../src/kubernetes/services/ai/agentgateway/README.md#the-ui)) |
| `grafana` | its administrator is named `admin`. It holds no Slack credential |
| `studio-alerts` | reads `SLACK_BOT_TOKEN`, `SLACK_CHANNEL_CRITICAL`, `SLACK_CHANNEL_WARNING` and `HEARTBEAT_URL` |

## Read by the deploy

The role `controller_secrets` runs first, on the Mac or the CI runner. It reads each
folder once and stops on a missing key, before anything changes
([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).

It writes three Secrets the operator does not own: `cloudflare-api-token` for cert-manager,
`infisical-credentials` in `secrets-infisical` for the operator itself, and `registry-auth` for `zot`.

| Key | Used to |
| --- | --- |
| `CLOUDFLARE_DNS01_TOKEN` | issue certificates. Written for cert-manager, which starts before the operator |
| `CLOUDFLARE_RECORDS_TOKEN` | write DNS records. external-dns reads it too |
| `CLOUDFLARE_SECURITY_TOKEN` | write the [edge rules](../concepts/networking.md#what-the-edge-filters) |
| `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_TUNNEL_ID`, `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` | configure the tunnel |
| `REGISTRY_PUSH_USERNAME`, `REGISTRY_PUSH_PASSWORD` | create the account CI pushes with |
| `REGISTRY_PULL_USERNAME`, `REGISTRY_PULL_PASSWORD` | create the read-only account |
| `TAILSCALE_OAUTH_CLIENT_ID`, `TAILSCALE_OAUTH_CLIENT_SECRET` | join the node to the private network. Read by a full `make deploy` only |

`CLOUDFLARE_TUNNEL_TOKEN` is not in this list: `cloudflared` alone reads it, as a unit.

## Read by CI

| Secret | Where | Read by |
| --- | --- | --- |
| `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET` | this repository's Actions secrets | the deploy, as `studio-host` |
| `CI_DEPLOY_SSH_PRIVATE` | this repository's Actions secrets | the deploy, to reach the node |
| `WATCH_HEARTBEAT_URL` | this repository's Actions secrets | Watch, to report that it passed |
| the registry accounts | `studio-ci` | image builds, the chart's publication |
| `ALERTS_WARNING_WEBHOOK_URL` | `studio-ci` | the job that reports a failed workflow |

An application's repository needs no secret to deploy. Its job is recognised by the token
GitHub signs for it.

## On the cluster's Mac

`~/.config/studio-infrastructure/.env`, readable by its owner alone, holds
`INFISICAL_CLIENT_ID` and `INFISICAL_CLIENT_SECRET`. With them, the Mac reads
`BACKUP_AGE_IDENTITY` in `/host` when someone verifies or restores a backup. The node has
only its public half.

## Limits to know

- **`BACKUP_AGE_IDENTITY` exists only in Infisical.** Losing that account makes every
  backup unreadable.
- **The deploy and the operator share one identity**, so the operator can read more than
  it needs ([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)).
- **No export contains the vault.** An application's own backup can contain credentials,
  such as Paperclip's key.
