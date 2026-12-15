# Secrets

Every secret this system reads, where it lives and who reads it. None is in
this repository; Infisical holds them, and `.env` holds only the identity that
reads Infisical. Why the tree is cut this way is
[ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md);
rotating one is [Operate](../guides/operate.md#rotating-credentials).

## The tree

One Infisical project, `studio-infrastructure`, whose folders mirror the
repository, plus `studio-ci` for what CI reads:

| Folder                              | Whose                                                          | Environments            |
| ----------------------------------- | -------------------------------------------------------------- | ----------------------- |
| `/host`                             | the node's own: Tailscale, cert-manager's DNS-01 token, the backups' key | `prod`         |
| `/services/<capability>/<service>`  | one Service's, derived from its folder                         | `prod`                  |
| `/applications/<app>`               | one Application's                                              | each it deploys to; `prod` for a shared app |
| `studio-ci`, `/`                    | the registry's two accounts                                    | `prod`                  |

A unit never names its folder: the chart derives it from the unit's kind,
capability and name, and the ownership policy refuses an application's
`InfisicalSecret` for any other folder or environment. Moving a unit moves its
folder.

### Where they are today

The founder has not yet moved the secrets into this tree (cutover step 26,
pending). `src/kubernetes/secrets-path-overrides.yaml` maps each
derived folder to the one its keys are in today; the chart, the ownership
policy, the `secrets` role and `src/scripts/lib/identity.sh` all read that one
table (`hazard: temporary`). A folder it does not list is read where derived.
Moving a folder is: the founder MOVES it (never recreates its keys), then its
line is deleted and the tree deployed; an `/applications/*` line also bumps the
chart's version. Cutover step 26 does it one folder at a time; the table is
`{}` when the move is done.

## Read by the deploy

`src/ansible/roles/secrets`, the first role of both playbooks, fetches the list
`infisical_secrets` of `group_vars/all/secrets.yml` on the controller (the Mac
or the runner), and stops on a missing key before anything deploys
([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
What it fetches is what the cluster's own operator cannot provide: the tokens
of units installed before the operator, Grafana's admin password, which its
upstream chart takes as a value, and the registry's accounts, from which the
deploy writes `registry-auth` and the pull Secret.

| Folder                              | Keys                                                                            | Read by                      |
| ----------------------------------- | ------------------------------------------------------------------------------- | ---------------------------- |
| `/host`                             | `CLOUDFLARE_DNS01_TOKEN`                                                        | both playbooks               |
|                                     | `TAILSCALE_OAUTH_CLIENT_ID`, `TAILSCALE_OAUTH_CLIENT_SECRET`                    | `site.yml` only              |
|                                     | `BACKUP_AGE_IDENTITY`                                                           | `make backup`, `make export-drill` |
| `/services/networking/external-dns` | `CLOUDFLARE_RECORDS_TOKEN`                                                      | both playbooks (the DNS records of no release) |
| `/services/networking/cloudflared`  | `CLOUDFLARE_TUNNEL_TOKEN`                                                       | both playbooks               |
| `/services/telemetry/grafana`       | `ADMIN_PASSWORD`                                                                | both playbooks               |
| `studio-ci`, `/`                    | `DOCKER_REGISTRY_USERNAME`, `DOCKER_REGISTRY_PASSWORD`: the push account        | both playbooks, app CI       |
|                                     | `REGISTRY_PULL_USERNAME`, `REGISTRY_PULL_PASSWORD`: the read-only account       | both playbooks               |

The Infisical identity itself (`INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET`)
comes from `.env` locally and from the repository's GitHub secrets in CI; the
deploy writes it into `platform-secrets/infisical-credentials` for the
operator.

`studio-ci` is a project of its own because CI reads it over GitHub OIDC:
the machine identity `studio-ci` (subject
`repo:jterrazz@18480834/*:ref:refs/{heads/main,tags/v*}`, main and the `v*` tag a
`deploy: release` environment ships from; audience `https://github.com/jterrazz`)
is a Viewer of that project and of nothing else.

## Synced into the cluster

A unit lists the keys each workload reads (`runtime.<workload>.secrets`,
`secretFiles`, or `runtime.chart.secrets` beside an upstream chart); the chart
renders one `InfisicalSecret` for the unit, which the operator syncs from the
unit's folder into `<unit>-secrets`, the only Secret the unit's workloads read.

| Unit             | Keys                                                                                        |
| ---------------- | ------------------------------------------------------------------------------------------- |
| cloudflared      | `CLOUDFLARE_TUNNEL_TOKEN`, as a file                                                        |
| external-dns     | `CLOUDFLARE_RECORDS_TOKEN`                                                                  |
| grafana          | `contact-point-slack.yaml`, rendered from the optional `SLACK_WEBHOOK_URL`                  |
| otel-collector   | `LANGFUSE_BASIC_AUTH`                                                                       |
| openpanel        | `DATABASE_URL`, `DATABASE_URL_DIRECT`, `COOKIE_SECRET`, `POSTGRES_PASSWORD`                 |
| plan             | `DATABASE_URL`, `APP_ENCRYPTION_KEY`, `BETTER_AUTH_SECRET`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` (the object store's as files), `POSTGRES_PASSWORD` |
| openknowledge    | `GH_TOKEN`                                                                                  |
| paperclip        | `DATABASE_URL`, `BETTER_AUTH_SECRET`, `PAPERCLIP_AGENT_JWT_SECRET`, `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET`, `POSTGRES_PASSWORD` |
| cli-proxy-api    | `MANAGEMENT_PASSWORD`                                                                       |
| mcp-gateway      | `UI_HTPASSWD`, as a file; each server's credential once it is active (`upstream/inactive.yaml`: `PLAN_API_KEY`, `GITHUB_MCP_TOKEN`, `GOOGLE_ADC_JSON`) |
| an application   | the keys its manifest lists, from `/applications/<app>` in the release's environment       |

Beside it, a unit whose image is in our registry (every application) gets a
second `InfisicalSecret`, from `studio-ci`'s `/`, rendered into
`registry-credentials` (`.dockerconfigjson` from the read-only account, in a
template the ownership policy holds byte for byte). The deploy itself writes
cert-manager's `cloudflare-api-token`, since cert-manager is installed before
the operator.

## GitHub and local secrets

| Where                            | Secrets                                                                                                                      |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `jterrazz/studio-infrastructure` | `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET`, `CI_DEPLOY_SSH_PRIVATE` (whose public half is `security_ci_deploy_pubkey`) |
| every app repository             | none: an app deploy authenticates with its job's OIDC token                                                                  |
| `.env` (gitignored)              | `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET`                                                                             |

A repave needs nothing new in Infisical: an app job reads the CA from k3s'
`/cacerts` and its identity from GitHub.
