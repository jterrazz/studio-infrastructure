# Policy

What the platform allows. **Each line of these files is a grant**: review a pull request that adds one as you would a
permission.

| File | Decides |
| --- | --- |
| [`applications.yaml`](applications.yaml) | what each application may do |
| [`cluster.yaml`](cluster.yaml) | budgets, exceptions to pod security, extra rights inside the cluster |
| [`private-routes.yaml`](private-routes.yaml) | what each private route answers to someone without access |
| [`cloudflare.yaml`](cloudflare.yaml) | what the edge blocks or challenges |
| [`tailscale.json`](tailscale.json) | a redacted copy of the private network's policy |

## The platform and its applications

The platform knows an application in two ways only: what it grants it, here, and what the application publishes about itself.
It never holds a copy of its files.

This repository once kept a copy of every application's manifest, to test the chart against them. Within a day they were stale, and
a change in someone else's repository could turn this one red
([ADR-042](../../../docs/decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

**A name of an application may appear here only where it is the platform's own decision**: in these files, in a service's `to`, in the
MCP gateway's policy, in the config of `grafana` and `health`, which call the relay and the prober, and in `host/`, for the runners and the public
error budgets. Anywhere else is a defect.

### What an application can be granted

| Key | Allows | Enforced by |
| --- | --- | --- |
| `instances` | a namespace per environment, where its repository may deploy | the namespaces and bindings the platform creates |
| `routes` | answering for a host, on one entrance: `tunnel` for the internet, `websecure` for the tailnet | admission, `app-deployer-ownership` |
| `quota` | more memory or volumes than the default | the namespace's quota |
| `grants: records` | listing every Record, and nothing else | the role `record-reader` |
| `grants: checked-units` | reaching the ports that checks name | network policies |
| `grants: gateway-mcp` | a one-hour credential for the MCP gateway, in the production pod | admission, `mcp-reader` |
| `repository` | another repository deploying this application | `app-deployer-ownership` |

A route also needs the application's own manifest to ask for it. The special rights travel in the chart, so they take a new chart
version and a new pin.

**Removing a line removes the right at the next deploy, with one exception.** Without its `instances` line, the namespace, its data **and
the repository's right to deploy there** all stay. To revoke that right, delete the RoleBinding `app-namespace-admin` in the namespace.
Retire the rest by hand.

### What its deploy may write

An application's job holds no key. GitHub signs a token for it, and the API server accepts it when the repository belongs to the account,
the job runs on `main` or a `v*` tag, its own workflow file is `.github/workflows/deploy.yaml`, and it calls the shared Deploy workflow at a pinned commit
([ADR-017](../../../docs/decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).

That identity then writes only what its own manifest would render
([ADR-039](../../../docs/decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)):

| Object | Limit |
| --- | --- |
| Namespaces | only its own `<app>-<environment>`, which the platform created |
| Images | only from its own path in the registry, by digest |
| Routes | only the hosts granted for that environment and that entrance |
| Volumes | only under `/srv/studio/volumes/applications/<app>/<environment>/` |
| Secrets | only its own Infisical folder, and the registry's read-only account |
| Network policies | only the shape the chart renders |
| Its Record | only about itself, with checks that call only itself |

Permissions and admission enforce this, not the chart: nothing forces a deploy to use the chart. The rules are in
`../charts/cluster/templates/`, under `rbac/` and `admission/`, and name no application.

## Private routes

Every private route has one line in `private-routes.yaml`: the refusal it owes to someone without a login, or `tailnet` if it trusts the
network. The live tests fail while the file and the routes differ.

## The edge

`cloudflare.yaml` holds the rules Cloudflare applies before a request reaches the cluster. Each platform deploy rewrites them, and **removes
any rule or account exemption that is not in the file**. An edit in the console lasts only until then.

The Free plan sets the limits: one rate rule per zone, counted over ten seconds, with a ten-second block. People behind one shared address
share the allowance, so a low threshold can block a whole office.

**`signews_crawlers` challenges one hosting network, on `sig.news` only.** Browsers run from Tencent's cloud, AS132203, open single pages
and count as readers. In the week to 21 December 2026 they sent about 97% of the audience events the collector accepted. A person on that
network, through a VPN for example, sees Cloudflare's check, usually without a puzzle, then the page. Verified crawlers skip the rule, and
every other network is untouched. A browser that passes the check is still counted, so compare the audience after a change.

1. **Edit the file** on a branch, then run `make check`.
2. **Preview**, on a machine that holds the deploy's identity, and read every deletion:

   ```bash
   cd src/ansible
   ansible-playbook playbooks/platform.yml --tags controller_edge --check --diff
   ```

   Stop on a permission error: the founder reviews the token `studio-security`. Never use a DNS token instead.
3. **Merge**, and follow the deploy. The same preview must then report no change.
4. **Ask a public address for a private name.** It must answer 403:

   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' https://jterrazz.com/ \
     -H 'Host: grafana.internal.jterrazz.com'
   ```

If real visitors are blocked, revert the change in git and deploy the revert.

**Before a private host ever goes through the edge**, the founder first configures an identity provider and requires a second factor on both
private wildcards. None goes through it today, and Cloudflare Access denies by default.

## The private network

The founder edits the Tailscale policy in its console. `tailscale.json` lets a reviewer read it. **Never paste it as it is**: it holds
placeholders for two logins and three addresses. Replace them in a private copy, compare it with the live policy, run its tests in the
console, then save. Keep the real values out of git.

Who reaches what, and which credential gives each tag, is in [Outside the repository](../../../docs/reference/outside.md#tailscale).
