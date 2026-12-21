# Policy

What the platform grants, line by line. For someone adding an application, a
host or a reader of Records, and for a reviewer who must see what a pull request
opens. Why the platform knows an application through these tables alone is
[Boundary](../concepts/boundary.md) and
[ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md).

Sources: `src/kubernetes/policy/applications.yaml` and
`src/kubernetes/policy/cluster.yaml`.

**Every line is a grant.** Removing one removes a right at the next deploy,
except an `instances` line: its namespace and data stay until someone retires
them by hand; adding one is a decision of the platform about someone else,
reviewed as such. An application absent from the policy has no host or special
grant. Admission still derives its default namespace rights from its repository.

## Applications

Read [application grants](../../src/kubernetes/policy/applications.yaml) for
each repository.

| Column | What the grant allows | Enforced by |
| --- | --- | --- |
| Hosts | an IngressRoute of the application for that host, and no other | the admission policy `app-deployer-ownership` |
| Grants, `records` | listing every Record of the cluster, and nothing else of the API | the ClusterRole `record-reader` |
| Grants, `checked-units` | dialling the ports that declared checks name | the NetworkPolicies the chart renders |
| Grants, `gateway-mcp` | a one-hour credential for the MCP gateway, mounted in the production pod | the admission policy `mcp-reader` |
| Deployed by | the repository whose GitHub identity may act as the application | `app-deployer-ownership` |

Each route grant names an instance and one entrypoint. The application declares
the route in its own manifest, and neither half produces the other
([Connections](../concepts/connections.md)). `make generate` projects the grants
into `charts/manifest/files/generated/grants.yaml`, which both charts read, and
refuses any other right.

## Cluster

Read the [cluster policy](../../src/kubernetes/policy/cluster.yaml) for shared
privileges.

The rollout order releases the old collector’s file lock before node-logs
opens the same database. This dependency grants no network flow.

## Policy that lives elsewhere

A grant sits with the thing it protects when that thing has its own file:

| Grant | Its one home |
| --- | --- |
| A Service admits a consumer | that Service's `manifest.yaml`, `exposes[].to` |
| A client of the MCP gateway | `src/kubernetes/services/ai/agentgateway/upstream/policy.yaml` and its manifest's `connections.clients` |
| Where Grafana sends a notification | `src/kubernetes/services/telemetry/grafana/upstream/contact-point-slack.yaml` |
| Which GitHub workflows the API server accepts | `src/ansible/roles/node_k3s/templates/authentication.yaml.j2`, from the names grammar |

## Console controls

The founder owns the Tailscale policy and Cloudflare Access. Watch probes
reachability and host substitution from the internet. A green probe says nothing
about the exact console settings.

- The [tailnet mirror](../../src/kubernetes/policy/tailscale.json) records
  the policy applied on 2026-12-18. **Never paste it as published.** In a
  private copy, replace both admin login placeholders and the three host
  addresses from the console. Compare against the current policy and run
  the [policy tests](https://tailscale.com/docs/reference/syntax/policy-file)
  there before saving. Keep private bindings out of Git.
- The [trust credentials](outside.md#tailscale) are separate. The mirror tests
  the grant for `tag:ci-deploy`. Check in the console that `studio-ci-deploy`
  issues only that tag.
- The founder configures identity and MFA before any private edge route.
  The wildcards stay unpublished.

## Cloudflare edge

The [edge policy](../../src/kubernetes/policy/cloudflare.yaml) owns both zone
entry points and the account IP allow list. Every platform deploy applies it.
[Networking](../concepts/networking.md#what-the-edge-filters) explains the scope
and [Check the edge](../guides/check-the-edge.md) shows the preview and the live
tests.
