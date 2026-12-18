# Security

The boundary is a series of gates, from the internet down to a single
object in the API server. Each gate is enforced in one place, explained by
one decision and proved by one check. This page is the map between the
three, and an honest list of what the gates do not cover.

> **For:** anyone judging whether a change weakens the estate, and any
> reviewer of a new exposure. **Before:** [Networking](networking.md),
> [Connections](connections.md). **Next:** [Secrets](secrets.md),
> [The boundary](boundary.md).

## What is protected, and from whom

The node holds every unit's data, the registry holds every image, and
Infisical holds every secret the workloads read. Three kinds of actor are
kept apart:

- **The internet** may reach the public routes and nothing else.
- **A tailnet peer** (the founder, an agent, a CI job) may reach private
  routes, and the API server only with an identity the cluster accepts.
- **An application's deploy** owns its namespaces and their reserved volumes,
  even though it talks to the same API server as the platform's deploy.

Several stores authenticate nothing by design, so each layer below assumes
the one above it can fail.

## The gates, outside in

```mermaid
flowchart TB
  internet(["Internet"]) --> g1["1. No public address, no open port"]
  g1 --> g2["2. Tunnel and tailnet: two entrypoints that cannot cross"]
  g2 --> g3["3. Default deny, flows by two-sided consent"]
  g3 --> g4["4. Pod security: restricted everywhere, named exceptions"]
  g4 --> g5["5. Admission: ownership, shape and grants"]
  g5 --> g6["6. Secrets: each unit reads its own folder"]
```

[Edge security](edge-security.md) covers the filters before the tunnel and
the account exemptions that can bypass them.

### At the node

The [k3s controls](../reference/k3s-controls.md) map the CIS assessment
to running settings, executable checks and the exceptions on this machine.

| Gate | What it enforces | Enforced in | Decision | Proved by |
| --- | --- | --- | --- | --- |
| No public address | nothing on the internet can open a connection to the node | the VM is reachable from the Mac and the tailnet alone | [ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md) | `api/boundary/internet.spec.ts` |
| No wildcard listener | nothing but sshd listens on every address | k3s `bind-address`, node-exporter's listen setting | ADR-006 | `node/listeners/wildcard.test.ts` |
| Tailnet policy | which tagged device may reach the node, on which ports | the Tailscale admin console; the node advertises `tag:cluster` | ADR-006, [ADR-048](../decisions/048-the-tailnet-policy-grants-people-by-group-and-machines-by-tag.md) | the policy's own tests in the console, outside CI |
| nft guard | the tailnet reaches 22, 80, 443 and 6443 alone; the NodePort range is dropped | `roles/node_access`, `nft-guard.service` | ADR-006 | `node/firewall/guard.test.ts` |
| sshd | keys alone, root included | `roles/node_access` | ADR-006 | `node/sshd/config.test.ts` |
| Encryption at rest | every Kubernetes Secret is encrypted in k3s' database | `secrets-encryption` in the k3s config | ADR-006 | `node/k3s/secrets-encryption.test.ts` |
| Data modes | the data root is 0700 and login files 0600 on the Mac | `roles/node_base` | none | `node/storage/modes.test.ts` |

### At the edge of the cluster

| Gate | What it enforces | Enforced in | Decision | Proved by |
| --- | --- | --- | --- | --- |
| The tunnel | public traffic arrives only by a tunnel dialled from inside | the `cloudflared` unit | [ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md) | `api/routes/public.spec.ts` |
| Traefik's source range | the LoadBalancer admits the tailnet range alone | Traefik's bundled config under `upstream/` | [ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md) | `policy/traefik/service.test.ts` |
| The entrypoint split | a private route cannot be reached from the tunnel, nor a public one through `websecure` | the manifest chart's routes | [ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md) | `policy/traefik/entrypoints.test.ts` |
| The MCP door | the OpenKnowledge web route excludes its MCP path | `except` on the upstream's route, `to: [agentgateway]` | [ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md) | `policy/agentgateway/jwks.test.ts`, the server's `mcp` check |

### Inside the cluster

| Gate | What it enforces | Enforced in | Decision | Proved by |
| --- | --- | --- | --- | --- |
| Consented flows | default deny; a flow needs the provider's `to` and the consumer's `consumes` | each manifest, rendered by the chart | [ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md) | `policy/network-policies/`, the chart's tests |
| Pod Security restricted | no privileged pod outside the labelled exception | `policy/cluster.yaml`, the k3s admission config | [ADR-018](../decisions/018-pod-security-baseline-is-enforced-by-default.md) | `node/k3s/pod-security.test.ts` |
| `host-access` | host network, host paths and privilege only in `kube-system` or for two named node agents | the `cluster` chart's admission policy | ADR-018 | `admission/host-access/policy.test.ts` |
| Application ownership | ownership of namespaces and PVs, constraints on routes, secrets and policies | the `cluster` chart: RBAC and `app-deployer-ownership` | [ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md) | `admission/app-deployer-ownership/`, `policy/rbac/github-actions.test.ts` |
| Record identity | a Record describes its own namespace's unit, and its checks dial that namespace | the `record-identity` policy | [ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md) | `admission/app-deployer-ownership/` |
| Secret readers | only an allow-list of service accounts may list Secrets cluster-wide | the operators' ClusterRoles | [ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md) | `policy/rbac/secrets.test.ts` |
| Own secrets folder | the unit folder and a separate, fixed registry pull template | the chart, and the ownership policy | [ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md) | `admission/app-deployer-ownership/secrets.test.ts` |
| Immutable chart versions | a published chart version is never written twice | the registry's config, `tools/deliver/chart.sh` | ADR-033 | the digest check of `make check` |

The paths under "Proved by" are in `specs/specs/`. The full admission suite needs a
throwaway cluster for its fixtures. The node repeats paired server dry runs
([Test](../guides/test.md)). The API audit log records at metadata level; it
observes, it does not enforce.

## How an application deploys with no stored secret

An application's CI holds no credential for the cluster. Its job presents
its GitHub OIDC token, and the API server accepts it as the user
`github:jterrazz/<repository>` when the workflow runs on `main` or a version
tag ([ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).
RBAC grants resource types and verbs. Admission checks
ownership, object constraints and host grants. It never fetches a Git
manifest or compares a Deployment byte for byte with Helm output.

```mermaid
sequenceDiagram
  participant CI as App CI job
  participant GH as GitHub OIDC
  participant API as API server
  participant ADM as Admission policy

  CI->>GH: request a token, audience studio-infrastructure
  GH-->>CI: signed token naming the repository and ref
  CI->>API: helm upgrade, as github:jterrazz/repo
  API->>ADM: is this object the manifest's shape, in this repo's namespace?
  ADM-->>API: admit or refuse
```

The hostnames an application may route and the rights it holds are the
platform's policy, in one file ([The boundary](boundary.md),
[Policy](../reference/policy.md)).

## What was rejected

- **A deploy token per application**, stored in each repository. Seven
  secrets to rotate, each one cluster access if leaked. An OIDC identity has
  nothing to steal at rest.
- **Trusting the chart alone.** The chart renders safe objects, but nothing
  forces a deploy to use it. Admission judges the object, whoever wrote it.
- **Authentication added in front of every store.** The Victoria stores and
  Redis are reached inside the cluster by named consumers only; the network
  policy is their gate, and one read-only door was added where readers needed
  less than writers (see below).

## What the gates do not cover

- **Egress is narrowed, not closed.** A unit that consumes `internet` can
  dial any public address; a compromised pod can still call out.
- **VictoriaMetrics' write port has no key.** Grafana and the collector are
  admitted to it. The prober and studio-os are admitted to a separate
  read-only door beside the store, not to the store itself.
- **The two Record readers dial port 6443 at any address.** The network
  plugin judges egress after address translation, so the API server is the
  node's address; the RBAC behind it grants `list records` alone.
- **Repositories share a registry push account.** A repository can push
  another's image, though the registry refuses to overwrite a chart version.
- **The deploy and operator share `studio-host`.** The founder accepts
  [access to the backup key](secrets.md#the-one-secret-that-cannot-be-regenerated)
  for now ([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)). The operator runs alone in `secrets-infisical`, Pod Security
  Admission enforces Restricted there, and only the operator's service
  account in that namespace can read `infisical-credentials`. Cluster-wide
  readers such as Traefik and cert-manager also have access.
- **The Mac is trusted.** It reaches the node as root, holds the data and the
  backups, and keeps `studio-host` credentials in `~/.config/studio-infrastructure/.env`.
- **`main` has no ruleset** on the public repositories: it accepts a force
  push. Deferred by the founder with the GitHub plan change.
- **The consoles are trusted.** Who holds which token, tag and identity is
  configuration no check here reads
  ([Outside the repository](outside.md)).

## What can go wrong

- **A gate is silently off.** That is what the proofs are for: Watch repeats route and cluster checks daily. Host checks run on deploy,
  admission tests on the disposable cluster. A red spec is a gate that stopped
  holding, not a flaky test.
- **A token outlives its purpose.** MCP client tokens last one year and name
  a namespace; a namespace rename or a leak means rotating them
  ([Rotate a credential](../guides/rotate-a-credential.md)).
- **A secret lands in git.** `make check-secrets` scans the working tree; the
  history holds credentials that were rotated
  ([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).

## Namespace budgets

The platform sets container defaults and budgets from `src/kubernetes/policy/cluster.yaml`.
Each service has exactly its declared number of claims. Applications declare
extra capacity in their instance policy. Each agent has its own privileged
namespace and the host permits no pods.

The budgets cover live usage and rolling replacements. Their sum exceeds
node capacity. A quota caps one namespace, so a rollout still depends on
free memory on the node. Check requests against allocatable memory before
raising a budget. A full claim count is expected.
