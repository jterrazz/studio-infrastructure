# Security

Nothing on the internet can open a connection to this machine. Inside, being on the
network gives no right either: two units talk only when each one names the other.

Several databases here ask for no password. The network rules are what protects them, and
that is why there are several barriers rather than one. Follow a visitor, an application
and a secret to meet them all.

## A visitor meets four barriers

Someone on the internet asks for a page.

1. **No address to attack.** The machine has no public one. It opens a tunnel to
   Cloudflare from inside, and visitors come down that tunnel
   ([ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).
2. **A filter at the edge.** Cloudflare limits bursts and refuses the names of private
   tools before the request reaches the Mac
   ([the edge](../../src/kubernetes/policy/README.md#the-edge)).
3. **Two doors that never cross.** Traefik has one entrance for the tunnel and one for the
   tailnet, our private network. Grafana is only on the second.
4. **A closed room.** The visitor reaches one application, which runs without root. It can
   call only the units that named it, and that it named itself
   ([ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md)).

A device on the tailnet does not own the place either. It reaches four ports of the
machine, and a CI job reaches fewer.

## Deploying without a stored credential

Each application deploys itself, and its repository holds no key to the cluster. A stolen
key would be worth the whole machine, so an application stores none.

1. **The job asks GitHub who it is.** GitHub signs a token that names the repository, the
   branch or tag, and the workflow that is running.
2. **Kubernetes checks the signature.** It accepts `main` or a version tag, and only the
   shared Deploy workflow, at a pinned commit
   ([ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).
3. **Admission judges each object.** This is the check Kubernetes runs before it writes
   anything. `signews-web` may update its own route. It may not claim Grafana's address, nor
   read another application's secrets
   ([ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)).

The chart that builds those objects is not trusted, because nothing forces a job to use it.
[What a deploy may write](../../src/kubernetes/policy/README.md#what-its-deploy-may-write)
has the full list.

## Secrets

No secret is in this repository. They live in Infisical, a hosted vault whose folders
mirror the repository.

```text
 A value is typed by hand
            │
 Infisical, the vault
   /applications/signews-api
            │ every 5 minutes
 The operator, in the cluster
            │ that folder, no other
 A Secret, for signews-api alone
            │ when the pod starts
 signews-api
```

A manifest lists the **keys** it needs, never where they are. The folder comes from the
unit's name, and admission refuses an application that asks for another. Nobody can
mistype a path into someone else's secrets
([ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md)). A tool's folder is
`/services/<capability>/<tool>`, and `/host` holds what belongs to no single unit.

A pod reads its secrets when it starts. So when a value changes, the operator restarts the
programs our chart runs. A tool installed from its own chart is restarted by hand
([Rotate a credential](../guides/rotate-a-credential.md)). Two other readers do not go
through the operator:

- **The deploy** reads a few before it changes anything, because some must exist before
  the operator does. It stops on a missing key
  ([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)). The list is
  [`deploy-secrets.yml`](../../src/ansible/inventories/group_vars/all/deploy-secrets.yml).
- **CI jobs** prove which repository they are, then read the registry accounts from
  `studio-ci`. It is a separate project because its reader comes from outside.

Only the maintainer writes values. An agent can check names, compare hashes and run the steps
around a secret, without ever seeing one. To list each key and its reader:
`make -s generate VIEW=secrets`.

### The one that cannot be replaced

Any credential can be issued again, except one: the private key that opens the backups. The
machine encrypts them with the public half, so it cannot read them back. Without the
private half, every backup is noise. It is never used by a unit or a deploy, only to verify
or restore.

### What GitHub stores

An application's repository needs no secret to deploy. This one has four Actions secrets,
because its deploy also configures the machine and the vendors.

| Secret | Read by |
| --- | --- |
| `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET` | the deploy, and the daily check for drift |
| `CI_DEPLOY_SSH_PRIVATE` | the same two, to reach the node |
| `WATCH_HEARTBEAT_URL` | Watch, to report that the daily tests passed |

## Every barrier has a test

A rule nobody checks is a hope. Each test below is under `specs/specs/`, and a red one means
a barrier stopped holding.

| What must hold | Set by | Test |
| --- | --- | --- |
| Nothing public reaches the node | its position ([ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)) | `api/boundary/` |
| The tailnet reaches ports 22, 80, 443 and 6443 only | role `node_firewall` | `node/firewall/` |
| Only sshd listens on every address | each tool's own settings | `node/listeners/` |
| ssh takes keys, never passwords | role `node_access` | `node/sshd/` |
| Secrets are encrypted in the cluster's database | role `node_k3s` | `node/k3s/` |
| The data folder is private to its owner | role `node_storage` | `node/storage/` |
| Public and private routes never mix | the manifest chart ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)), Traefik ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)) | `api/routes/`, `policy/traefik/` |
| No flow without both sides | network rules from the chart | `policy/network-policies/` |
| No root, no privilege, except `kube-system` and two named node agents | Pod Security ([ADR-018](../decisions/018-pod-security-baseline-is-enforced-by-default.md)) | `node/k3s/`, `admission/host-access/` |
| An application writes only what is its own, and speaks only for itself | permissions, admission | `admission/app-deployer-ownership/` |
| Only named operators list Secrets everywhere | permissions | `policy/rbac/` |

Which device reaches which port is set in Tailscale's console, and
[tested there](../reference/outside.md#tailscale). Budgets in `policy/cluster.yaml` stop one
unit from taking the whole machine.

The admission tests run on a throwaway cluster before a merge. The machine's run after each
platform deploy. The others run then and every morning. [k3s controls](../../specs/specs/node/k3s/README.md)
compares the node with a public security benchmark.

## What the gates do not cover

- **The Mac is trusted.** It runs the virtual machine and holds the data. Whoever controls
  it controls everything.
- **The consoles are trusted.** No test reads who holds which vendor token
  ([Outside the repository](../reference/outside.md)).
- **The vault does not split everything.** Its plan cannot limit an identity to one folder.
  The deploy and the operator share `studio-host`, a risk the maintainer accepted.
- **The applications partly trust each other.** They belong to one person, and share the account
  that pushes images. A published chart version cannot be overwritten.
- **Going out is narrowed, not closed.** A unit that asks for `internet` can call any
  public address.
- **The maintainer can bypass the checks on `main`.** There is no second person to approve.

## What was rejected

- **A deploy token per application.** Seven secrets to rotate, each worth the cluster if
  it leaks.
- **A login in front of every internal store.** The network rules already name who may
  reach it.
- **Encrypted secrets in git.** The history keeps every former value.
- **A vault project per unit.** More identities for one person to manage, and no reader
  that needs the split.

## Next

- [Rotate a credential](../guides/rotate-a-credential.md): a secret leaked, or must change.
- [Policy](../../src/kubernetes/policy/README.md): what each application was granted.
