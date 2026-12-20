# studio-infrastructure

The whole infrastructure of a one-person studio, on one machine. A single
k3s cluster on a Mac mini runs three public products, the tools the founder
and his AI agents work in, and the telemetry that watches both. This
repository configures the platform. Each application ships from its own
repository. The [repave guide](docs/guides/repave-the-cluster.md) explains
how to restore both around the data.

```mermaid
flowchart LR
  visitors(["Visitors"]) --> edge["Cloudflare edge"]
  team(["Founder, agents, CI"]) --> tailnet["Tailnet"]

  subgraph mac["One Mac mini"]
    subgraph k3s["k3s, in a Linux VM"]
      door["Traefik"]
      door --> services["Services<br/>third-party tools, by capability"]
      door --> apps["Applications<br/>the founder's code"]
    end
    data[("Data on the Mac's disk")]
  end

  edge -- "outbound tunnel" --> door
  tailnet -- "private hosts" --> door
  services --- data
  apps --- data
```

## Why it exists

A fleet of small applications does not need a cloud bill or a control plane
to babysit. It needs somewhere to run, a way in, a place for secrets and
data, and a way to know it works. One machine provides all four, and a
strict contract keeps it understandable by one person and operable by
agents.

## The five ideas

1. **One machine, no state to manage.** The virtual machine's existence is
   the only provisioning state. Nothing listens on a public address: the
   public comes in through a tunnel the cluster dials out, everyone else
   over a private network. Data lives on the Mac's disk and outlives the
   cluster.
2. **Everything that runs is a unit.** One folder, one `manifest.yaml`, one
   chart. A vendor's database tool and the founder's own API are described
   by the same file; namespaces, secrets paths, routes, certificates and
   network policies are derived from it.
3. **One tree, mirrored everywhere.** A service is filed by the capability
   it brings, and that place is its namespace, its secrets folder, its
   dashboards folder and its data directory. One word finds everything a
   unit owns.
4. **Boundaries by consent.** A flow between two units exists only when both
   declare it. An application deploys itself, as its own identity, and the
   cluster checks ownership, host grants and object shapes. The platform
   holds no copy of any application.
5. **Health is declared, alerts ask for action.** Each unit says what
   healthy means; one prober checks them all. Critical alerts cover outside harm
   or imminent loss. Warnings also reach the founder. Detail checks stay in
   Studio OS.

## What runs

| Capability | Brings | Services |
| --- | --- | --- |
| `networking` | the ways in, names, certificates | Traefik, Cloudflare Tunnel, external-dns, cert-manager |
| `secrets` | each unit's secrets, from Infisical | the Infisical operator |
| `registry` | images and the published chart | zot |
| `telemetry` | metrics, logs, traces, dashboards, alerts | the VictoriaMetrics family, OpenTelemetry Collector, Grafana |
| `analytics` | product analytics | OpenPanel |
| `workspace` | planning and knowledge | Kaneo, OpenKnowledge 1.0.1 |
| `ai` | the model gateway, the MCP door, the agents' control plane | cli-proxy-api, agentgateway, Paperclip |

Applications live in their own repositories and join by shipping one file:
`signews-api`, `signews-web`, `jterrazz-web`, `spwn-web`, and the three that
complete the platform, `studio-prober`, `studio-alerts` and `studio-os`.

## An application, in one file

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
    resources: { cpu: 100m, memory: 256Mi }

health:
  probes:
    my-app: { ready: /health }
```

```yaml
environments:
  prod:
    deploy: release
    connections:
      exposes:
        - { name: web, kind: http, host: my-app.jterrazz.com, to: [internet] }
```

The two blocks are one `.infrastructure/manifest.yaml`. The application's
own CI renders it with the chart published from here and deploys it with no
stored secret. Every key is in
[the manifest reference](docs/reference/manifest.md).

## Quick start

```bash
make check     # every gate CI runs on the tree, no cluster needed
make deploy    # create the VM if absent, then configure the whole machine
make test      # question the live platform and the node
make help      # every other gesture
```

Start with `make check`. Run the [local deploy](docs/guides/release.md)
on the cluster Mac with `studio-host` credentials in `~/.config/studio-infrastructure/.env` and the volume
directories prepared. The VM can be created before secrets are validated.

## Where to go next

| You are | Start with |
| --- | --- |
| discovering the project | [A tour of the estate](docs/start/tour.md) |
| after the reasoning | [Principles](docs/concepts/principles.md), then [Architecture](docs/concepts/architecture.md) |
| shipping an application | [Add an application](docs/guides/add-an-application.md) |
| changing the platform | [Your first change](docs/start/first-change.md), then [Develop](docs/guides/develop.md) |
| facing an alert | [Respond to an alert](docs/guides/respond-to-an-alert.md) |
| looking for anything else | [the map of the manual](docs/README.md) |

The [decision records](docs/decisions/) explain why the platform works this
way. Track commitments, owners and progress in the private Infrastructure
project in Kaneo. Link the relevant issue or pull request from the task.
