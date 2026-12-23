# Policy

Who may do what, in five short files. **Each line is a permission**, so review a pull request that adds one as you would hand
over a key.

| File | Decides |
| --- | --- |
| [`applications.yaml`](applications.yaml) | what each application may do |
| [`cluster.yaml`](cluster.yaml) | memory and pod budgets, and the few exceptions to pod security |
| [`private-routes.yaml`](private-routes.yaml) | what each private address answers to someone without a login |
| [`cloudflare.yaml`](cloudflare.yaml) | what Cloudflare blocks or challenges before a request arrives |
| [`tailscale.json`](tailscale.json) | a redacted copy of the private network's rules |

## What an application can be granted

`signews-web` has the smallest useful grant: two environments and one public address.

```yaml
signews-web:
  instances: {prod: release, staging: push}
  routes:
    prod:
      tunnel: [sig.news]
```

| Key | Allows |
| --- | --- |
| `instances` | a namespace per environment, where its repository may deploy |
| `routes` | answering for an address: `tunnel` for the internet, `websecure` for the private network |
| `quota` | more memory than the default, or volumes. **Without it, an application has none** |
| `grants: records` | listing what every unit publishes about itself, and nothing else |
| `grants: checked-units` | reaching the ports that health checks name |
| `grants: gateway-mcp` | a one-hour credential for the MCP gateway, in the production pod |
| `repository` | another repository deploying this application |

A route needs both sides: the address is granted here, and asked for in the application's own manifest. The three `grants`
travel in the chart, so they take a new chart version and a new pin.

**Removing a line removes the right at the next deploy, with one exception.** Without its `instances` line, the namespace, its
data **and the repository's right to deploy there** all stay. To revoke that right, delete the RoleBinding
`app-namespace-admin` in the namespace. Retire the rest by hand.

## What its deploy may write

An application's job holds no key: GitHub vouches for it ([how](../../../docs/concepts/security.md#deploying-without-a-stored-credential)).
Its workflow file must be `.github/workflows/deploy.yaml`. It may then write only what its own manifest would produce
([ADR-039](../../../docs/decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)):

| Object | Limit |
| --- | --- |
| Namespaces | its own `<app>-<environment>`, which the platform created |
| Images | from its own path in the registry, by digest |
| Routes | the addresses granted for that environment and that entrance |
| Volumes | under `/srv/studio/volumes/applications/<app>/<environment>/` |
| Secrets | its own Infisical folder, and the registry's read-only account |
| Network policies | the shape the chart renders |
| Its Record | about itself, with checks that call only itself |

Kubernetes enforces this, not the chart, because nothing forces a deploy to use the chart. The rules are in
`../charts/cluster/templates/`, under `rbac/` and `admission/`, and name no application.

## The platform holds no copy of an application

It knows two things about each one: what it grants, here, and what the application publishes about itself. This repository once
copied every manifest to test the chart against them. Within a day the copies were stale, and a change in someone else's
repository could turn this one red
([ADR-042](../../../docs/decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

**So an application's name appears here only where the platform decides something**: these files, a service's `to`, the MCP
gateway's policy, the settings of `grafana` and `health`, and `host/`. Anywhere else is a defect.

## Private routes

Every private route has one line in `private-routes.yaml`: the refusal it owes to someone without a login, or `tailnet` if it
trusts the network. The live tests fail while the file and the routes differ.

## The edge

Each platform deploy rewrites Cloudflare's rules from `cloudflare.yaml`, and **removes any rule or exemption that is not in the
file**. An edit in the console lasts only until then.

- **Private names are blocked**, so a private tool cannot be reached through the public side.
- **Bursts are limited** to 100 requests in ten seconds per address, then blocked for ten. The Free plan sets that window, and
  allows one such rule per zone. People behind one shared address share the allowance, so a lower limit could block a whole
  office.
- **One hosting network is challenged on `sig.news`** (`signews_crawlers`), because its automated browsers were counted as
  readers. A person on that network sees Cloudflare's check, usually without a puzzle, then the page. Verified crawlers and
  every other network are untouched. A browser that passes is still counted, so compare the audience after a change.

To change a rule:

1. **Edit the file** on a branch, then run `make check`.
2. **Preview**, on a machine that holds the deploy's identity, and read every deletion:

   ```bash
   cd src/ansible
   ansible-playbook playbooks/platform.yml --tags controller_edge --check --diff
   ```

   Stop on a permission error: the maintainer reviews the token `studio-security`. Never use a DNS token instead.
3. **Merge**, and follow the deploy. The same preview must then report no change.
4. **Ask a public address for a private name.** It must answer 403:

   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' https://jterrazz.com/ \
     -H 'Host: grafana.internal.jterrazz.com'
   ```

If real visitors are blocked, revert the change in git and deploy the revert.

**No private address goes through the edge today**, and Cloudflare Access denies by default. Before one ever does, the maintainer
configures an identity provider and requires a second factor on both private wildcards.

## The private network

The maintainer edits Tailscale's policy in its console. `tailscale.json` lets a reviewer read it.

**Never paste it as it is**: it holds placeholders for two logins and three addresses. Replace them in a private copy, compare
it with the live policy, run its tests in the console, then save. Keep the real values out of git.

Who reaches what, and which credential gives each tag, is in
[Outside the repository](../../../docs/reference/outside.md#tailscale).
