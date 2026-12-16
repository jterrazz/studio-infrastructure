# Security

The boundary, gate by gate. Each gate is enforced in one place, explained by
one decision and proved by one check; this page is the map between them. What
to type when a gate misbehaves is [Operate](../guides/operate.md).

## What is protected

The node holds every unit's data, the registry every image, and Infisical every
secret the workloads read. Several stores authenticate nothing by design
(VictoriaMetrics, VictoriaLogs, VictoriaTraces, ClickHouse, Redis), and the
model gateway cli-proxy-api and OpenKnowledge's MCP server take no client key.
So the network is the boundary for them, and each layer below assumes the one
above it can fail.

## The gates, outside in

| Gate                   | What it enforces                                                                                                                                              | Where                                                                                     | Why                                                                                  | Proved by                                                    |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ | ------------------------------------------------------------ |
| No public address      | nothing on the internet can open a connection to the node                                                                                                     | the VM is reachable only from the Mac's loopback and the tailnet                          | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)                   | `api/boundary/internet.spec.ts`                              |
| No wildcard listener   | nothing on the node but sshd listens on every address                                                                                                         | `bind-address` in the k3s config, node-exporter's `listenOnAllInterfaces: false`          | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)                   | `host/listeners/wildcard.test.ts`                            |
| Tailnet policy         | the node carries `tag:cluster`, which initiates one thing, ssh to the agent workstation; CI on `main` or `v*` (`tag:ci`) reaches it on 22, 443 and 6443 alone, a job in a GitHub environment (`tag:ci-deploy`) on 6443 alone | the Tailscale admin console; `roles/tailscale` advertises the tag                         | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)                   | the policy file's own `tests`                                |
| nft guard              | the tailnet reaches 22, 80, 443 and 6443 alone; other OrbStack machines reach nothing; the NodePort range is dropped                                          | `roles/security`, `nft-guard.service`                                                     | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)                   | `host/firewall/guard.test.ts`                                |
| The tunnel             | public traffic arrives only by an outbound tunnel cloudflared dials                                                                                           | `services/networking/cloudflared/`                                                        | [ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)     | `api/routes/public.spec.ts`                                  |
| Traefik's source range | Traefik's LoadBalancer admits `100.64.0.0/10` alone and allocates no NodePort                                                                                 | `services/networking/traefik/upstream/helm-chart-config.yaml`                             | [ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)                  | `cluster/traefik/service.test.ts`                            |
| The entrypoint split   | a private route sits on `websecure`, which cloudflared cannot reach; a public one on `tunnel`, which the tailnet cannot                                       | `charts/manifest` routes, Traefik's `tunnel` entry `to: [cloudflared]`                    | [ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)       | `cluster/traefik/entrypoints.test.ts`                        |
| Consented flows        | every namespace is default-deny; a flow exists when the provider's `to` and the consumer's `consumes` both name it                                            | `connections` of each manifest, rendered by `charts/manifest`; baselines in `charts/cluster` | [ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md)              | `cluster/network-policies/`, the chart's tests               |
| Pod Security baseline  | no namespace runs privileged pods unless labelled so (`services-telemetry` alone)                                                                             | the k3s admission config, `charts/cluster/values.yaml`                                    | [ADR-018](../decisions/018-pod-security-baseline-is-enforced-by-default.md)          | `host/k3s/pod-security.test.ts`                              |
| `host-access`          | host network, PID, IPC, hostPath and privileged containers in kube-system, or for two named telemetry agents, only                                            | `charts/cluster/templates/admission/host-access.yaml`                                     | [ADR-018](../decisions/018-pod-security-baseline-is-enforced-by-default.md)          | `admission/host-access/policy.test.ts`                       |
| App ownership          | an application writes only into its own namespaces, and only the objects its manifest renders, in their shape                                                 | `charts/cluster/templates/rbac/app-deployers.yaml`, `.../admission/app-deployer-ownership.yaml` | [ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md) | `admission/app-deployer-ownership/`, `cluster/rbac/github-actions.test.ts` |
| Record identity        | a Record names its own namespace's unit, and every check dials a Service of that namespace, whoever writes it                                                 | `charts/cluster/templates/admission/record-identity.yaml`                                 | [ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md) | `admission/app-deployer-ownership/`              |
| Secret readers         | exactly an allow-list of service accounts may list Secrets cluster-wide; admission never sees a read                                                          | the operators' ClusterRoles                                                               | [ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md) | `cluster/rbac/secrets.test.ts`                               |
| Own secrets folder     | a unit syncs its derived Infisical folder and no other, in its own environment                                                                                | `charts/manifest/templates/secrets.yaml`, the ownership policy                            | [ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md)             | `admission/app-deployer-ownership/secrets.test.ts`           |
| Immutable charts       | a published chart version is never written twice                                                                                                              | `services/registry/zot/upstream/config.json`, `src/scripts/chart.sh publish`                             | [ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md) | replayed on a throwaway zot only                           |
| The MCP door           | an MCP server is reached through the gateway alone                                                                                                            | `except` on the upstream's route, its `to: [agentgateway]`                                 | [ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md) | its `mcp` check, through the gateway (not yet)   |
| Encryption at rest     | every Secret is encrypted in `state.db`                                                                                                                       | `secrets-encryption: true` in the k3s config                                              | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)                   | `host/k3s/secrets-encryption.test.ts`                        |
| sshd                   | keys alone, root included                                                                                                                                     | `roles/security`'s drop-in                                                                | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)                   | `host/sshd/config.test.ts`                                   |
| Data modes             | the Mac data root is 0700 and the model login's files 0600; OrbStack shows files as their reader's, so pods still read and write                     | `roles/base`                                                                              | none                                                                                 | `host/storage/modes.test.ts`                                    |

The paths under "Proved by" are in `specs/specs/`; how each runs is
[Test](../guides/test.md#the-suite-file-by-file). The admission specs run on a
throwaway cluster only, since they impersonate applications. The API audit log
(`audit-policy.yaml.j2`, Metadata level, never bodies) records rather than
enforces.

## What the gates do not cover

- **Egress is narrowed, not closed.** An application reaches DNS, the public
  internet if it consumes it, and the units it names; a compromised pod can
  still dial out.
- **VictoriaMetrics has no read-only door.** Its port takes writes and
  deletions without a key, and Grafana, the collector, the prober and the
  portal are admitted to it. A vmauth in front, admitting the readers on the
  query path alone, is open work.
- **The two Record readers dial port 6443 at any address.** kube-router judges
  egress after DNAT, so the API server is the node's address; the RBAC behind
  it grants `list records` alone.
- **One registry push account and one Infisical identity serve every
  repository.** The registry stops a chart version being overwritten, not one
  repository pushing another's image.
- **The Mac is trusted.** It reaches the node as root through OrbStack, holds
  the data directory and the exports, and its `.env` holds the Infisical
  identity of the deploy.
