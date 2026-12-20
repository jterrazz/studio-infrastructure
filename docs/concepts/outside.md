# Outside the repository

Some of the estate cannot live in a file: an account, a token's scope, a
trust between two services, a power socket. This page is the inventory of
that outside: each console, what is configured there, what it is called, why,
and which file here holds its other half. Read it when a console looks
unfamiliar, or before touching one.

> **For:** the founder in a console, and an agent that must tell him exactly
> what to click. **Before:** [Secrets](secrets.md), [Security](security.md).
> **Next:** [Rotate a credential](../guides/rotate-a-credential.md),
> [External pairs](../reference/external-pairs.md).

## Why it exists

The tree rebuilds the cluster. It rebuilds no account. In December 2026 the
state of the consoles was held by one long working session: which token had
which scope, which webhook was revoked, which tag a credential carried. A
fact held that way is lost with the session, and the next reader either
guesses or widens a permission to make something work.

The founder manages identity and trust. The deploy reconciles the DNS
and edge settings listed below
([ADR-046](../decisions/046-console-state-is-converged-by-the-deploy.md)).
What must stay outside is named here, with its reason.

## The rule for every console

- **One credential, one job.** A credential is named `studio-<job>` and
  carries the permissions of that job alone
  ([ADR-047](../decisions/047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
- **The account owns it, not a person.** Where the vendor offers both, the
  credential belongs to the account or the workspace.
- **Its value goes straight from the console into Infisical**, typed by the
  founder. No agent, pull request, chat or log sees it.
- **Federation before storage.** Jobs join Tailscale by GitHub OIDC.
  Application CI uses OIDC for the cluster and `studio-ci`. The platform
  deploy still needs an SSH key and the `studio-host` client credentials.

## Cloudflare

One account, on the Free plan, with three zones: `jterrazz.com`, `sig.news`
and `spwn.sh`. It carries the DNS, the tunnel and the [edge filters](edge-security.md).

### What the deploy owns

| Object | Source here | Applied by |
| --- | --- | --- |
| The tunnel's alias and its single catch-all rule | `src/ansible/roles/controller_dns/tasks/tunnel.yml` | every platform deploy |
| The two private wildcards | `src/ansible/inventories/group_vars/all/dns.yml` | every platform deploy |
| Each public host's record | the unit's route | external-dns |
| The custom firewall rule, the rate limit, the account's IP allow list | `src/kubernetes/policy/cloudflare.yaml` | every platform deploy |

The next deploy reconciles the owned rules. external-dns updates public
records continuously and leaves them in place when a route disappears.

### What the founder owns

- **The zones** and their SSL mode, Full (Strict).
- **The tunnel `studio-infrastructure`** and its connector credential,
  `CLOUDFLARE_TUNNEL_TOKEN`
  ([cloudflared](../../src/kubernetes/services/networking/cloudflared/README.md)).
- **Access.** Default deny; both private wildcards stay unpublished.
- **Status page.** The former manual name `status.jterrazz.com` returned
  NXDOMAIN from both authoritative servers on 2026-12-18. The public
  health check uses `health.jterrazz.com/healthz`.
- **The account API tokens** below.

### Account tokens

The studio uses account tokens. In the console they are under the account's
settings, in its access management, **Account API Tokens** (in the French
interface: Paramètres du compte, Gestion d'Access, Jetons d'API du compte).
A user token sits elsewhere, under the profile, and none is used.

| Token | Permissions | Infisical key | Read by |
| --- | --- | --- | --- |
| `studio-mcp` | Zone, DNS, Zone WAF, Firewall Services and Analytics Read on all zones | `/services/ai/agentgateway`, `CLOUDFLARE_MCP_TOKEN` | MCP gateway |
| `studio-tunnel` | Cloudflare One Connector: cloudflared, Edit | `/services/networking/cloudflared`, `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` | the deploy |
| `studio-security` | Zone WAF Edit, Firewall Services Edit, Zone Read on all zones; Account Firewall Access Rules Edit | `/host`, `CLOUDFLARE_SECURITY_TOKEN` | the deploy |
| `studio-dns` | DNS Edit, Zone Read on all zones | `/services/networking/external-dns`, `CLOUDFLARE_RECORDS_TOKEN` | external-dns, the deploy |
| `studio-certificates` | DNS Edit, Zone Read on all zones | `/services/networking/cert-manager`, `CLOUDFLARE_DNS01_TOKEN` | the deploy, for cert-manager |

`CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_TUNNEL_ID` are in `/services/networking/cloudflared`.
The controller uses the tunnel ID and `studio-dns` for the alias and
`studio-tunnel` for the catch-all. The connector token stays in
`/services/networking/cloudflared`.

The two DNS tokens hold the same permissions on purpose. A leak of
cert-manager's is revoked without touching public records, and the reverse.

See [Edge security](edge-security.md) for Free plan limits and
[Rotate a credential](../guides/rotate-a-credential.md#cloudflare-account-tokens)
for the checks before revocation.

## Tailscale

The tailnet is the only private way in. Its policy file is edited in the
admin console.

### The policy model

Admins in `group:admins` may reach their own devices and the cluster on
all ports. Tailscale SSH requires a check for access to their own devices.
Admins own all three tags. The Mac mini hosting the cluster VM is
`cluster-host`, distinct from the tagged VM. The founder's laptop is
`macbook`. Paperclip agents run on `agent-mac`.

| Source | Destination | Allowed TCP ports |
| --- | --- | --- |
| `tag:cluster` | `agent-mac` | 22 |
| `tag:ci` | `tag:cluster` | 22, 443, 6443 |
| `tag:ci-deploy` | `tag:cluster` | 6443 |

The [redacted mirror](../reference/policy.md#console-controls) includes
the access tests. The founder applies changes in the console.

### How a machine joins

| Credential | Kind | Trusts | Intended tags |
| --- | --- | --- | --- |
| `studio-ci-main` | trust credential | `repo:jterrazz/*:ref:refs/heads/main` | `tag:ci` |
| `studio-ci-release` | trust credential | `repo:jterrazz/*:ref:refs/tags/v*` | `tag:ci` |
| `studio-ci-deploy` | trust credential | `repo:jterrazz@18480834/*:environment:*` | `tag:ci-deploy` |
| the node's OAuth client | `TAILSCALE_OAUTH_CLIENT_ID` and its secret in `/host` | the host play | `tag:cluster` |

A GitHub environment replaces the ref in the OIDC subject. The founder
grants **Auth Keys Write** to `studio-ci-deploy` for `tag:ci-deploy` alone.
The [production check](https://github.com/jterrazz/studio-prober/actions/runs/50356000550)
tested the same node before deployment. TCP 6443 was reachable before
and after blocked connections to TCP 22 and 443
([ADR-048](../decisions/048-the-tailnet-policy-grants-people-by-group-and-machines-by-tag.md)).

## Model clients

On the tailnet, including local development, set these in the client process.

```sh
export OPENAI_BASE_URL=https://cli-proxy-api.internal.jterrazz.com/v1
export OPENAI_API_KEY=gateway-noauth
```

The placeholder satisfies clients that require a key. The private route
controls access. In the cluster the [connection](gateways.md#the-model-gateway)
supplies both settings. A provider credential must never enter the catalog.

## Infisical

Infisical's cloud, on the Free plan. The founder is the only writer of
values.

| Project | Environments | Holds | Read by |
| --- | --- | --- | --- |
| `studio-infrastructure` | `prod`, `staging` | `/host`, `/services/<capability>/<service>`, `/applications/<app>` | the identity `studio-host` |
| `studio-ci` | `prod` | the registry accounts, the CI warning webhook | the identity `studio-ci`, and `studio-host` for the registry accounts |

For the first Kaneo login, connect to the tailnet, open
[Kaneo](https://kaneo.internal.jterrazz.com) and choose email and password.
Use `KANEO_FOUNDER_EMAIL` and `KANEO_FOUNDER_PASSWORD` in
`studio-infrastructure`, `prod`, `/services/workspace/kaneo`.
Only the founder needs these keys. The workload reads neither.

- **`studio-host`** authenticates with a client id and secret. Three places
  hold them: the Mac's `~/.config/studio-infrastructure/.env`, this
  repository's Actions secrets, and the operator's Secret in the cluster.
- **`studio-ci`** has no secret. It trusts the GitHub OIDC token of a
  `jterrazz` workflow on `main` or a version tag.

The Free plan has no role scoped to a folder and both project slots are
used. One identity therefore reads the whole tree, for the deploy and for
the operator alike. The founder accepted that on 2026-12-18
([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)).

## Slack and Better Stack

The relay and Better Stack have separate delivery paths to Slack
([Alerting](alerting.md#who-watches-the-chain)).

- **One Slack app, `Studio`.** Its bot token posts the relay's messages in
  `#alerts-critical` and `#alerts-warning`. Its one incoming webhook posts
  CI failures in `#alerts-warning`.
- **No direct webhook from Grafana.** The old one to `#alerts-critical` is
  revoked and its key deleted: Grafana calls the relay alone.
- **Better Stack team token `studio-mcp`.** Read and write, stored as
  `BETTERSTACK_MCP_TOKEN` under `/services/ai/agentgateway`. The gateway
  allows reads and three incident actions (acknowledge, resolve and comment).
- **Better Stack, Free plan.** Five monitors and two heartbeats, **Alerting**
  and **Infrastructure**, named for what each proves alive. It posts through
  its own Slack integration and by email, so it needs neither the machine
  nor the relay.
- **No monitor on `signews-next.jterrazz.com`**: the host is retiring.
- **No maintenance window and no quiet hours.** A planned cut pages like
  any other, by the founder's rule of 2026-12-16.

| Value | Kept in |
| --- | --- |
| The bot token and both channel ids | `/applications/studio-alerts`, `prod` |
| The CI webhook, `ALERTS_WARNING_WEBHOOK_URL` | `studio-ci`, `prod` |
| The **Alerting** heartbeat, `HEARTBEAT_URL` | `/applications/studio-alerts`, `prod` |
| The **Infrastructure** heartbeat, `WATCH_HEARTBEAT_URL` | this repository's Actions secrets |

The steps are [Connect alert monitors](../guides/connect-alert-monitors.md).

## GitHub

- **Actions secrets of this repository**, four: `CI_DEPLOY_SSH_PRIVATE`,
  `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET` and
  `WATCH_HEARTBEAT_URL`. See [Secrets](secrets.md) for their readers.
- **The deploy job has no environment**, since an environment rewrites the
  subject Tailscale trusts ([CI](../reference/ci.md)).
- **Renovate remains enabled in application repositories.** The founder
  disabled it here on 2026-12-17 in `renovate.json`. Individual bot PRs
  created noise around deliberate pins and backup dependencies. Infrastructure
  upgrades move in groups to the latest official stable releases. Verify
  digests, regenerate derived files and test each group end to end,
  including upgrade and restore rehearsals ([Versions](../reference/versions.md)).
- **OpenKnowledge's token** is a fine-grained personal access token limited
  to the contents of `jterrazz/studio-knowledge`
  ([its README](../../src/kubernetes/services/workspace/openknowledge/README.md)).
- **Classic branch protection** requires passing checks on `main` here,
  in the shared Actions repository and in the alert relay. Inspect Settings
  → Branches for required checks. Settings → Rules → Rulesets is a separate
  control. A public ruleset lookup on 19 December 2026 returned no entries.
  A denied lookup cannot establish the state of a private repository.
- **GitGuardian** scans the repositories. Agents cannot read or resolve its
  incidents with the current access.

### GitHub App

The founder registered [jterrazz-studio-ci](https://github.com/settings/apps/jterrazz-studio-ci)
because GitHub had already assigned the name `studio-ci`. The App is public.
The installation on `jterrazz` covers all repositories. The controller checks
the account, repository visibility and a local switch before registration.

- **Metadata** read discovers repositories. **Actions** read finds queued jobs.
  **Administration** read and write registers and removes disposable runners.
- **Plan** read uses **Enable Device Flow** and **Expire user authorization
  tokens** for [monthly usage](ci-runners.md#monthly-allowance).
  The agents' Mac polls GitHub and needs no webhook.

The installation key stays on the agents' Mac. Neither registration nor
billing needs Contents permission. Confirm the effective permissions in
the App console after an installation change.

### Mobile design kit

The two mobile builds use the private `package-design` action at a reviewed
commit. GitHub gives the runner temporary read access to download the
action. The action stages the kit for the mobile build. A mobile workflow
has no reason to sign an installation token that could administer runners.

[Private action sharing](https://docs.github.com/en/actions/how-tos/reuse-automations/share-across-private-repositories)
extends to private repositories under the account. Review outside
collaborators and access to workflow logs before adding a repository or
a reader. If that boundary becomes too wide, restrict distribution before
granting access.

## The machines

- **Two infrastructure Macs.** One runs the VM that is the cluster; the other is where the
  agents work. Their device names predate the naming rule and their rename
  is deferred ([Names](names.md#names-outside-the-tree)).
- **Power is not protected.** On 2026-12-15 an undervoltage reset took the
  cluster Mac down for 22 minutes with databases open. A safe shutdown
  requires battery power for both the Mac and the router, a signal from
  the UPS to macOS and a verified shutdown before the battery runs out.
- **Offsite backup is pending.** Local backups share the cluster disk.
  A verified export is copied by hand to the second Mac. Recovery still
  depends on the [decryption key in Infisical](secrets.md#the-one-secret-that-cannot-be-regenerated).

## What was rejected

- **Pulumi or Terraform for the consoles.** Both keep a state file about
  objects the vendor's API already describes, and the state outlived its
  target once ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).
  Pulumi's tools and local state are gone from both Macs.
- **Cloudflare user tokens.** They belong to a profile, are listed away from the
  account, and die or widen with the person.
- **One Cloudflare token for everything.** A leak in any reader would have
  been a leak of the tunnel, the records and the filters together.
- **A second Infisical identity on the Free plan.** It would still read the
  whole project, for one more credential to keep.

## What can go wrong

- **A console is edited and nobody writes it here.** Nothing catches it.
  The change to this page is part of the console change.
- **A deploy overwrites a console edit** to a rule the tree owns. That is
  the design: edit the policy file.
- **A token is recreated with a wider scope** because the narrow one failed.
  Compare with the table above before saving it.
- **A superseded credential is left alive.** After proving the replacement,
  revoke the old one and [verify the result](../guides/rotate-a-credential.md#prove-it).
- **The account itself is lost.** No file restores a Cloudflare account, a
  tailnet or an Infisical project; this page is what a rebuild reads.

## Where it lives

- The edge policy and the redacted tailnet policy: `src/kubernetes/policy/`.
- The keys the deploy reads: `src/ansible/inventories/group_vars/all/deploy-secrets.yml`.
- Every key and its reader: [Secrets](../reference/secrets.md).
