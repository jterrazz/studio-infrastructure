# studio-infrastructure

One cluster on one machine: single-node k3s on an OrbStack VM on the dev Mac.
Public traffic enters through an outbound Cloudflare tunnel, private traffic
over the tailnet, and nothing listens on a public address. Apps live in their
own repositories and deploy themselves, as their GitHub OIDC identity, through
the `manifest` chart published here, the same chart that renders every platform
service.

## Why

A fleet of small apps does not need a cloud bill or a control plane to babysit.
One machine, rebuilt from this tree in one command, keeps the whole estate
reproducible: the VM's existence is the only state, Ansible configures it,
Helmfile deploys onto it, and an app joins by shipping one manifest rather than
by being registered here.

## In 30 seconds

A unit is one `manifest.yaml`: a platform service in
`src/kubernetes/services/<capability>/<service>/`, or an app in its own repository
(`.infrastructure/manifest.yaml`), whose CI renders the chart published from here:

```yaml
apiVersion: studio.jterrazz.com/v2
kind: Application

identity:
  name: my-app
  title: My app
  description: What it is, in one sentence.

runtime:
  my-app:
    port: 3000
    resources:
      cpu: 100m
      memory: 256Mi

health:
  probes:
    my-app:
      ready: /health

environments:
  prod:
    deploy: release
    connections:
      exposes:
        - name: web
          kind: http
          host: my-app.jterrazz.com
          to: [internet]
```

Every key is [the manifest reference](docs/reference/manifest.md); what an app
owes the cluster is [the deploy contract](docs/reference/deploy-contract.md).
A platform service writes the same file with `kind: Service`; its capability
(networking, secrets, registry, telemetry, analytics, workspace, ai) is its
folder, its namespace and its secrets folder.

## Quick start

```bash
make deploy    # create the VM if absent, then configure the whole machine
make check     # the checks CI runs on the tree
make test      # the platform contract and the node, from this Mac
make help      # every other gesture
```

The deploy reads the Infisical identity in `.env`; the playbook's first role
fetches every other secret from Infisical and fails on a missing one
([Secrets](docs/reference/secrets.md)).

## Layout

`src/` holds what runs (`ansible/`, `kubernetes/`, `scripts/`), `specs/` what
proves it (the platform contract, a TypeScript suite), `docs/` what explains it.
[docs/README.md](docs/README.md) is the map of the manual; start at
[Architecture](docs/concepts/architecture.md), deploy an app with
[the deploy contract](docs/reference/deploy-contract.md), and open
[Operate](docs/guides/operate.md) when something is broken.
