# Policy

Every right the platform gives, and what enforces it. **Each line of these files is a
grant**: review a pull request that adds one as you would a permission.

Why applications are known here only by their grants is
[The boundary](../concepts/boundary.md).

| File in `src/kubernetes/policy/` | Decides |
| --- | --- |
| [`applications.yaml`](../../src/kubernetes/policy/applications.yaml) | what each application may do |
| [`cluster.yaml`](../../src/kubernetes/policy/cluster.yaml) | budgets, exceptions to pod security, extra rights inside the cluster |
| [`private-routes.yaml`](../../src/kubernetes/policy/private-routes.yaml) | what each private route answers to someone without access |
| [`cloudflare.yaml`](../../src/kubernetes/policy/cloudflare.yaml) | what the edge blocks |
| [`tailscale.json`](../../src/kubernetes/policy/tailscale.json) | a redacted copy of the private network's policy |

## Applications

| Key | Allows | Enforced by |
| --- | --- | --- |
| `instances` | a namespace per environment, where the repository's identity may deploy | the namespaces and bindings the platform creates |
| `routes` | answering for a host, on one entrance: `tunnel` for the internet, `websecure` for the tailnet | the admission policy `app-deployer-ownership` |
| `quota` | more memory or volumes than the default | the namespace's quota |
| `grants: records` | listing every Record, and nothing else | the role `record-reader` |
| `grants: checked-units` | reaching the ports that checks name | network policies |
| `grants: gateway-mcp` | a one-hour credential for the MCP gateway, in the production pod | the admission policy `mcp-reader` |
| `repository` | another repository deploying this application | `app-deployer-ownership` |

A route also needs the application's own manifest to ask for it. Neither half produces
the other.

**Removing a line removes the right at the next deploy, with one exception.** Without its
`instances` line, the namespace, its data **and the repository's right to deploy there** all stay.
To revoke that right, delete the RoleBinding `app-namespace-admin` in the namespace. Retire the rest by
hand.

`make generate` copies the grants into the published chart and refuses an unknown one.

## Grants that live elsewhere

A right sits beside what it protects when that thing has its own file.

| Grant | Its one home |
| --- | --- |
| A service admits a consumer | that service's `manifest.yaml`, `exposes[].to` |
| A client enters the MCP gateway and calls a tool | the gateway's `upstream/policy.yaml` |
| Grafana sends alerts to the relay | Grafana's `upstream/contact-point-slack.yaml` |
| The API server accepts a GitHub workflow | `src/ansible/roles/node_k3s/templates/authentication.yaml.j2` |

## Console controls

The founder edits the Tailscale policy in its console. The copy here lets a reviewer read
it, and cannot be applied.

**Never paste it as it is.** In a private copy, first replace the two logins and the three
addresses that are placeholders. Compare it with the live policy, run its
[tests](https://tailscale.com/docs/reference/syntax/policy-file) in the console, then save.
Keep the real values out of git.

The credentials that give each tag are separate, and listed in
[Outside the repository](outside.md#tailscale). The policy's tests do not check them.

## Cloudflare edge

Each platform deploy applies `cloudflare.yaml` and removes any rule or account exemption
that is not in it. To change one, follow [Check the edge](../guides/check-the-edge.md).
