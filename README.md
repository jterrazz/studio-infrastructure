# studio-infrastructure

The whole infrastructure of a one-person studio, on one Mac mini. A single
k3s cluster runs three public products, the tools the founder and their AI
agents work in, and the telemetry that watches it all.

It is built for one goal: **an infrastructure one person can understand, and
agents can operate without relying on that person's memory.** Everything that
runs is described by one kind of file, everything around it is derived, and a
rule that can be checked by a machine is.

```mermaid
flowchart LR
  visitors(["Visitors"]) --> edge["Cloudflare edge"]
  team(["Founder, agents, CI"]) --> tailnet["Tailnet<br/>(private network)"]

  subgraph mac["One Mac mini"]
    subgraph k3s["k3s, in a Linux VM"]
      door["Traefik"]
      door --> services["Services<br/>third-party tools"]
      door --> apps["Applications<br/>the founder's code"]
    end
    data[("Data on the Mac's disk")]
  end

  edge -- "tunnel dialled from inside" --> door
  tailnet -- "private hosts" --> door
  services --- data
  apps --- data
```

## How it works, in five questions

| Question | Answer | Read |
| --- | --- | --- |
| **Run**: what runs, and where? | One virtual machine. Everything on it is a *unit*: one folder, one `manifest.yaml` | [Units](docs/concepts/units.md) |
| **Reach**: who can talk to what? | No port is open to the internet. A flow exists only when both ends declare it | [Networking](docs/concepts/networking.md) |
| **Protect**: what must never leak or be lost? | Each unit reads its own secrets. Data outlives the cluster and is exported every night | [Security](docs/concepts/security.md) |
| **Change**: how does a change reach production? | Two roads: this repository deploys the platform, each application deploys itself | [Delivery](docs/concepts/delivery.md) |
| **Observe**: how do we know it works? | Each unit declares what healthy means. One prober checks, and an alert asks for an action | [Health](docs/concepts/health.md) |

## What a unit looks like

This is a complete application. Its `.infrastructure/manifest.yaml` is all it
writes to run here:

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

The namespace, route, DNS record, network policies, probes and alert follow
from it. The platform only has to
[grant the hostname](docs/guides/add-an-application.md#2-in-this-repository).

## Use it

```bash
make check                # every gate CI runs on the tree, no cluster needed
make diff                 # what your change would do to the cluster
make test VANTAGE=auto    # question the live platform
make help                 # everything else
```

Merging a change that touches the platform deploys it. `make deploy` builds the
machine itself, from the cluster Mac only ([Release](docs/guides/release.md)).

## Where to go next

| You want to | Start with |
| --- | --- |
| discover the project | [A tour of the estate](docs/start/tour.md), twenty minutes, nothing to install |
| understand why it is built this way | [Principles](docs/concepts/principles.md), then [Architecture](docs/concepts/architecture.md) |
| put an application on it | [Add an application](docs/guides/add-an-application.md) |
| change the platform | [Your first change](docs/start/first-change.md) |
| fix something | [Respond to an alert](docs/guides/respond-to-an-alert.md) |
| find anything else | [The manual](docs/README.md) |
