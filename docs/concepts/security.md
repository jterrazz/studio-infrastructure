# Security

Protection is a series of gates, from the internet down to a single object in
the cluster. Each is enforced in one place and proved by one check. This page
maps them, and says plainly what they do not cover.

> **Protect** · **Security** · [Secrets](secrets.md) · [Data](data.md)

## Who is kept apart

- **The internet** may reach the public routes, nothing else.
- **A device on the tailnet** (the founder, an agent, a CI job) may reach the
  private routes, and the Kubernetes API with an identity it accepts.
- **An application's deploy** may write in its own namespaces and data
  directory, although it talks to the same API as the platform's deploy.

Several stores check no password by design, so each gate assumes the one
before it can fail.

```mermaid
flowchart TB
  internet(["Internet"]) --> g1["1. No public address"]
  g1 --> g2["2. Two entrances that cannot cross"]
  g2 --> g3["3. Flows closed unless both ends consent"]
  g3 --> g4["4. Pods without privileges"]
  g4 --> g5["5. Admission: who may write what"]
  g5 --> g6["6. One secrets folder per unit"]
```

## The gates and their proofs

Most proofs are tests under `specs/specs/`. A red one means a gate stopped
holding.

### On the machine

| Gate | Holds | Enforced by | Proof |
| --- | --- | --- | --- |
| No public address | nothing on the internet can open a connection to the node | the VM's position ([ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)) | `api/boundary/` |
| Tailnet policy | which device reaches which port | the Tailscale console ([ADR-048](../decisions/048-the-tailnet-policy-grants-people-by-group-and-machines-by-tag.md)) | the policy's own tests, in the console |
| Firewall | the tailnet reaches ports 22, 80, 443 and 6443 alone | role `node_firewall` | `node/firewall/` |
| Listeners | nothing but sshd listens on every address | each component's own config | `node/listeners/` |
| ssh | keys only | role `node_access` | `node/sshd/` |
| Encryption at rest | Kubernetes Secrets are encrypted in k3s' database | the k3s config | `node/k3s/` |
| File modes | the data root is private to its owner | role `node_storage` | `node/storage/` |

[k3s controls](../reference/k3s-controls.md) compares the node with the CIS
benchmark.

### At the entrances

| Gate | Holds | Enforced by | Proof |
| --- | --- | --- | --- |
| Tunnel | public traffic arrives only through it | `cloudflared` ([ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)) | `api/routes/` |
| Tailnet entrance | Traefik admits the tailnet range alone | Traefik's config ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)) | `policy/traefik/` |
| The split | a private route is never on the public entrance | the manifest chart ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)) | `policy/traefik/` |

### In the cluster

| Gate | Holds | Enforced by | Proof |
| --- | --- | --- | --- |
| Consent | no flow without both ends | network policies the chart renders ([ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md)) | `policy/network-policies/` |
| Restricted pods | no root, no privilege, no host access, except `kube-system` and the two node agents by name | Pod Security and admission ([ADR-018](../decisions/018-pod-security-baseline-is-enforced-by-default.md)) | `node/k3s/`, `admission/host-access/` |
| Ownership | an application writes only its own namespaces, routes, volumes and secrets | permissions and admission ([ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)) | `admission/app-deployer-ownership/` |
| Honest Records | a unit describes itself alone, and its checks dial itself alone | admission ([ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)) | `admission/app-deployer-ownership/` |
| Secret readers | only named operators list Secrets cluster-wide | permissions | `policy/rbac/` |
| Budgets | one namespace cannot take the whole machine | quotas in `policy/cluster.yaml` | the cluster refuses the excess |

Admission tests that need fixtures run on a throwaway cluster before a merge.
Machine checks run after each platform deploy. The others run then and every
morning.

## Deploying without a stored credential

An application's repository holds no key to the cluster. Its job presents the
token GitHub signs for it, and the API server recognises the repository, the ref
and the pinned shared workflow that is running
([ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).

```mermaid
sequenceDiagram
  participant CI as Application job
  participant GH as GitHub
  participant API as Kubernetes API
  participant ADM as Admission

  CI->>GH: ask for a signed token
  GH-->>CI: repository X, on main or a version tag, running the shared Deploy
  CI->>API: deploy, as github:jterrazz/X
  API->>ADM: may X write this object, here?
  ADM-->>API: yes, or the rule it breaks
```

Admission judges each object, whoever wrote it. It does not trust the chart,
because nothing forces a deploy to use it.

## What the gates do not cover

- **The Mac is trusted.** It is root on the node and holds the data, the
  backups and the deploy credentials.
- **The consoles are trusted.** No check reads who holds which token
  ([Outside the repository](../reference/outside.md)).
- **One Infisical identity reads the whole tree**, for the deploy and for the
  operator in the cluster, the backup key included. The founder accepted this
  risk
  ([ADR-049](../decisions/049-one-infisical-identity-reads-the-whole-tree.md)).
- **Going out is narrowed, not closed.** A unit that consumes `internet` can
  call any public address.
- **The metrics store accepts writes without a key** from the units admitted
  to it. The prober and Studio OS read through a separate read-only door;
  Grafana does not yet.
- **All repositories push with one registry account**, so one could overwrite
  another's image. A published chart version cannot be overwritten.
- **The founder can bypass branch protection.** `main` requires green checks
  and refuses a force push; administrators are exempt.

## What was rejected

- **A deploy token per application.** Seven secrets to rotate, each worth the
  cluster if it leaks.
- **A login in front of every internal store.** Named consumers reach them
  over policies already enforced.
