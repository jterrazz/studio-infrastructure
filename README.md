# studio-infrastructure

**Write one file, get a production.** An application says what it is in one
`manifest.yaml`. It gets its address, its DNS record, its secrets, a closed network, a
nightly backup, health checks and alerts.

This repository is everything a one-person studio runs, on one Mac mini: its public
products, the tools the founder and their AI agents work in, and what watches over them.
It is built so that **one person can understand it, and agents can operate it without
relying on that person's memory.**

## What it gives

- **Ship without asking.** Each application deploys itself from its own repository. The
  platform only grants it a place and a hostname.
- **Nothing is open by default.** The machine has no port on the internet. Two units talk
  only if [both say so](src/kubernetes/charts/manifest/README.md#why-two-signatures).
- **Data outlives everything else.** It stays on the Mac when the cluster is destroyed and
  rebuilt. Every night is exported, encrypted, and proved by a weekly restore.
- **One message when something needs you.** Each unit says what healthy means. One prober
  checks it every minute, and an alert asks for an action or does not exist.
- **Agents that work safely.** They reach models and tools through two doors that hold the
  credentials and decide who may call what.
- **A platform that rebuilds from this repository.** Applications are then replayed from a
  recorded list. What lives in vendors' accounts is [written down](docs/reference/outside.md).

**What it does not give: a second machine.** When the Mac stops, everything stops, and the
backups share its disk. That is a choice: a few minutes of outage are acceptable, a lost
row is not ([Principles](docs/concepts/principles.md)).

## How it looks

```mermaid
flowchart LR
  visitors(["Visitors"]) --> edge["Cloudflare edge"]
  team(["Founder, agents, CI"]) --> tailnet["Tailnet<br/>(private network)"]

  subgraph mac["One Mac mini"]
    subgraph k3s["k3s, in a Linux VM"]
      door["Traefik"]
      door --> services["Services<br/>other people's tools"]
      door --> apps["Applications<br/>the founder's code"]
    end
    data[("Data on the Mac's disk")]
  end

  edge -- "tunnel dialled from inside" --> door
  tailnet -- "private hosts" --> door
  services --- data
  apps --- data
```

## The one file

This is a complete application:

```yaml
apiVersion: studio.jterrazz.com/v2
kind: Application
identity: { name: my-app, title: My app, description: Serves the public site. }

runtime:
  my-app: { port: 3000, resources: { cpu: 100m, memory: 256Mi } }
health:
  probes: { my-app: { ready: /health } }

environments:
  prod:
    deploy: release
    connections:
      exposes: [{ name: web, kind: http, host: my-app.jterrazz.com, to: [internet] }]
```

One chart turns it into everything the cluster needs. The founder's code and a vendor's
database tool are described by the same file.

## The repository

| Folder | What it is for |
| --- | --- |
| [`src/ansible/`](src/ansible/README.md) | **the machine**: from a bare Mac to a running cluster |
| [`src/kubernetes/`](src/kubernetes/README.md) | **what runs on it**: how a folder becomes a running unit |
| [`src/kubernetes/charts/manifest/`](src/kubernetes/charts/manifest/README.md) | the contract: every key of the file, and what it produces |
| [`src/kubernetes/policy/`](src/kubernetes/policy/README.md) | who may do what |
| [`src/kubernetes/host/`](src/kubernetes/host/README.md) | what belongs to no single tool: disks, backups, public errors |
| [`src/kubernetes/services/`](src/kubernetes/services/README.md) | the tools, and what each brings |
| `specs/` | the questions asked of the live platform after every deploy ([Test](docs/guides/test.md)) |
| `tools/` | the scripts behind `make`; `make help` lists them |
| [`docs/`](docs/README.md) | what crosses every folder: principles, security, data, procedures, decisions |

## Use it

```bash
make check                # every gate CI runs on the tree, no cluster needed
make diff                 # what your change would do to the cluster
make test VANTAGE=auto    # question the live platform
make help                 # everything else
```

Merging a change that touches the platform deploys it.

| You want to | Go to |
| --- | --- |
| understand how it all fits | [Architecture](docs/concepts/architecture.md) |
| put an application on it | [Add an application](docs/guides/add-an-application.md) |
| add a tool | [Services](src/kubernetes/services/README.md#add-a-service) |
| change the platform | [Develop](docs/guides/develop.md) |
| fix something, now | [Operate](docs/guides/operate.md) |
