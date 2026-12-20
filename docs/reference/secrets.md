# Secrets

Secrets the platform deploy and service manifests reference, where it lives and who reads it. For someone
who must create, find or rotate one. No secret is in this repository:
the inventory lists names and readers only. Why the tree is cut this way and how a value travels to a pod is
[Secrets](../concepts/secrets.md) and
[ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md);
rotating one is [Rotate a credential](../guides/rotate-a-credential.md).

Sources: `src/ansible/inventories/group_vars/all/deploy-secrets.yml` and the
`secrets`, `secretFiles` and `secretTemplates` of every manifest under
`src/kubernetes/`.

## The tree

Two Infisical projects. `studio-infrastructure` mirrors the repository;
`studio-ci` holds what CI reads.

| Folder | Whose | Environments |
| --- | --- | --- |
| `/host` | the node's own: the tailnet join, the shared edge policy, the backups' key | `prod` |
| `/services/<capability>/<service>` | one Service's, derived from its folder | `prod` |
| `/applications/<app>` | one Application's | each environment it deploys to |
| `studio-ci`, `/` | the registry accounts and CI warning webhook | `prod` |

A unit never writes its folder: the chart derives it from the unit's kind,
capability and name ([Names](names.md)), and the admission policy refuses an
application's `InfisicalSecret` for any other folder or environment. Moving a
unit moves its folder.

`studio-ci` stays a project of its own because CI reads it over GitHub OIDC.
A separate project is the narrowest boundary for an identity federated from
outside, and the push account must not sit in the folder the registry itself
reads.

## The Studio Slack app

The relay reads `SLACK_BOT_TOKEN`, `SLACK_CHANNEL_CRITICAL` and
`SLACK_CHANNEL_WARNING` in `/applications/studio-alerts` under `prod`.
The **Studio** Slack app also owns the incoming webhook used by CI for
`#alerts-warning`. Grafana needs no Slack credential.

## Read by Warn

The warning job reads `ALERTS_WARNING_WEBHOOK_URL` in `studio-ci`, environment
`prod`, path `/`, with the existing GitHub OIDC identity. Only that key is
exported to the job. No repository holds a GitHub secret for this webhook.
[Connect alert monitors](../guides/connect-alert-monitors.md) covers rotation
and the delivery test.

## Read by the deploy

The role `controller_secrets` runs first in both playbooks, on the controller
(the Mac or the CI runner). It fetches each folder once and stops on a
missing key before anything deploys
([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
It fetches only what the cluster's own operator cannot provide.

Read the [folder and key names](../../src/ansible/inventories/group_vars/all/deploy-secrets.yml) for the deploy.

| Key | What it is for |
| --- | --- |
| `CLOUDFLARE_DNS01_TOKEN` | cert-manager's DNS-01 challenge. The deploy writes it into the Secret `cloudflare-api-token`, since cert-manager is installed before the operator |
| `CLOUDFLARE_SECURITY_TOKEN` | [Edge security](../concepts/edge-security.md) on the controller alone |
| `CLOUDFLARE_RECORDS_TOKEN` | DNS only, shared by controller_dns and external-dns |
| `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_TUNNEL_ID`, `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` | the controller converges the tunnel alias and configuration |
| `CLOUDFLARE_TUNNEL_TOKEN` | cloudflared alone, through its operator-managed Secret |
| `REGISTRY_PUSH_USERNAME`, `REGISTRY_PUSH_PASSWORD` | the registry's write account, hashed into the Secret `registry-auth` that zot mounts; CI logs in with it to push images and the chart |
| `REGISTRY_PULL_USERNAME`, `REGISTRY_PULL_PASSWORD` | the read-only account, hashed into the same Secret; every unit whose image is in the registry pulls with it |
| `TAILSCALE_OAUTH_CLIENT_ID`, `TAILSCALE_OAUTH_CLIENT_SECRET` | joining the node to the tailnet, a host-layer gesture, so fetched by `site.yml` alone |

Three more secrets are read outside that list:

| Secret | Where | Read by |
| --- | --- | --- |
| `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET` | `~/.config/studio-infrastructure/.env` on the Mac, GitHub secrets of this repository in CI | the deploy as `studio-host`, which also writes them into `secrets-infisical/infisical-credentials` for the operator |
| `BACKUP_AGE_IDENTITY` | `/host` | `make backup MODE=verify` and `make restore-test`, on the Mac alone; the node holds only the public half |
| `CI_DEPLOY_SSH_PRIVATE` | a GitHub secret of this repository | Deploy, to reach the node as root over the tailnet |

## Synced into the cluster

A unit lists the keys each workload reads. The chart renders one
`InfisicalSecret` for the unit; the operator syncs the unit's folder into
`<unit>-secrets`. A Service template selects only declared keys and rendered
entries. An Application syncs its whole folder by default.
Workloads reference individual keys. A key missing from
Infisical fails the pod loudly instead of arriving empty.

Run `make -s generate VIEW=secrets` to join folder and key names with consumers.
Template references are inferred from the source and may be incomplete.

What the table cannot say:

- **grafana** uses the literal admin user `admin`. Both contact points
  send requests to the relay.
- **agentgateway** uses `UI_HTPASSWD`. Its clear UI password stays on the
  [agent workstation](../../src/kubernetes/services/ai/agentgateway/README.md#the-ui). Each
  waiting server is written whole in its `upstream/inactive.yaml`: the key,
  its folder and its narrowest scope.
- **zot** mounts `registry-auth`, which the deploy writes from the two
  registry accounts above. It is not synced by the operator.
- **An application** reads the keys its own manifest lists, from
  `/applications/<app>` in the environment of the release. They are listed in
  its repository, not here.

Beside its own Secret, a unit whose image is in the in-house registry gets a
second `InfisicalSecret`, from `studio-ci`, rendered into
`registry-credentials`: a `.dockerconfigjson` built from the read-only
account, in a template the admission policy holds byte for byte.

## GitHub and local secrets

| Where | Secrets |
| --- | --- |
| `jterrazz/studio-infrastructure` | `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET`, `CI_DEPLOY_SSH_PRIVATE` (public half `node_access_ci_deploy_pubkey`), `WATCH_HEARTBEAT_URL` |
| every application repository | none: its deploy authenticates with the job's OIDC token |
| `~/.config/studio-infrastructure/.env` (0600) on the Mac under `~/.config/studio-infrastructure` (0700) | `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET` |

A job on `main` or a `v*` tag of any `jterrazz` repository reads `studio-ci`
as the machine identity of that name, a Viewer of that project and of nothing
else. The registry pull and push names live at the project root.
The signing inputs under `/spwn` share that Viewer. A narrow request
does not limit the identity. Isolate signing before retiring fallback
credentials. The cluster CA travels in the pinned connect-cluster action.
After replacing it, review every caller before replaying a fleet.

## What is not covered

- Infisical holds the only documented copy of `BACKUP_AGE_IDENTITY`.
  [Recovery](../guides/back-up-and-restore.md#what-exists) depends on access
  to that account. The nightly export omits the Infisical vault. Application
  backups can contain credentials, including the key in
  [Paperclip home](../guides/back-up-and-restore.md#3-restore-one-thing-from-an-export).
- The deployment and the operator share `studio-host`. This lets the
  operator read the registry push account
  ([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)).
