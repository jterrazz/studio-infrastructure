# Architecture

The whole on one page: what exists, how the parts depend on each other, and
which repository owns what. Each part links to the page that explains it.

> **The whole** · [Principles](principles.md) · **Architecture** · next:
> [The node](node.md)

## The picture

```mermaid
flowchart TB
  visitor(["Visitors"]) --> edge["Cloudflare edge"]
  people(["Founder, agents, CI"]) --> tailnet["Tailnet"]

  subgraph mac["The cluster Mac"]
    subgraph node["The node: a Debian VM in OrbStack"]
      subgraph k3s["k3s"]
        tunnel["cloudflared"] --> traefik["Traefik"]
        traefik --> services["Services"]
        traefik --> applications["Applications"]
      end
    end
    disk[("Volumes and backups")]
  end

  edge -- "tunnel dialled from inside" --- tunnel
  tailnet -- "private HTTPS" --> traefik
  tailnet --> api["k3s API and ssh"]
  services --- disk
  applications --- disk
```

Nothing listens on a public address. The data is on the Mac, outside the
virtual machine, so the machine can be destroyed and rebuilt around it.

## Three levels

| Level | What it is | Declared in | Deployed by |
| --- | --- | --- | --- |
| **Host** | what no single tool owns: the machine, the cluster, the ingress | `src/ansible/`, `src/kubernetes/host/` | this repository |
| **Services** | third-party tools | `src/kubernetes/services/<capability>/<service>/` | this repository |
| **Applications** | the founder's own code | each application's repository, `.infrastructure/` | that repository, as itself |

Host and services form the **platform**. With the applications, they form the
**estate**. Who wrote the code decides the level, not how important it is
([ADR-037](../decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).
So the alert relay is an application, even though the platform relies on it.

## The one object at the centre

Every service and application is a **unit**: one folder with one
`manifest.yaml`. It says what runs, what it stores, who it talks to and what
healthy means. One chart turns it into everything else.

```mermaid
flowchart LR
  manifest["manifest.yaml"] --> chart["The manifest chart"]
  chart --> run["Run<br/>workloads"]
  chart --> reach["Reach<br/>routes, DNS, network policies"]
  chart --> protect["Protect<br/>secrets, volumes"]
  chart --> record["Observe<br/>a Record: identity, flows, checks"]

  record --> prober["studio-prober<br/>runs the checks"]
  record --> os["studio-os<br/>shows the estate"]
```

The chart is published. An application's pipeline renders exactly what the
platform's own deploy renders, which is what lets it deploy without anyone
here being involved.

## Five families

| Family | The question | How it is answered |
| --- | --- | --- |
| **Run** | What runs, where, under which name? | [One machine](node.md) runs [units](units.md), and their place in the tree gives every [name](names.md) |
| **Reach** | Who can talk to what? | [Two ways in](networking.md), then [consent from both ends](connections.md) of a flow. Models and agent tools sit behind [two gateways](gateways.md) |
| **Protect** | What must not leak or be lost? | [A series of gates](security.md), [one secrets folder per unit](secrets.md), [volumes that outlive the cluster](data.md) |
| **Change** | How does a change reach production? | [Two roads](delivery.md), a [narrow boundary](boundary.md) between platform and applications, [one home per shared fact](sharing.md) |
| **Observe** | How do we know it works? | [Signals](telemetry.md) in three stores, [health](health.md) declared by each unit, [alerts](alerting.md) that ask for action |

## What runs

A **capability** is what a tool brings to the cluster, and the folder it is
filed under. Each name links to the tool's own page.

| Capability | Brings | Services |
| --- | --- | --- |
| `networking` | the ways in, DNS, certificates | [traefik](../../src/kubernetes/services/networking/traefik/README.md), [cloudflared](../../src/kubernetes/services/networking/cloudflared/README.md), [external-dns](../../src/kubernetes/services/networking/external-dns/README.md), [cert-manager](../../src/kubernetes/services/networking/cert-manager/README.md) |
| `secrets` | each unit's secrets, from Infisical | [infisical](../../src/kubernetes/services/secrets/infisical/README.md) |
| `registry` | images and the published chart | [zot](../../src/kubernetes/services/registry/zot/README.md) |
| `telemetry` | metrics, logs, traces, dashboards, alerts, the public verdict | [victoria-metrics](../../src/kubernetes/services/telemetry/victoria-metrics/README.md), [victoria-logs](../../src/kubernetes/services/telemetry/victoria-logs/README.md), [victoria-traces](../../src/kubernetes/services/telemetry/victoria-traces/README.md), [otel-collector](../../src/kubernetes/services/telemetry/otel-collector/README.md), [kube-state-metrics](../../src/kubernetes/services/telemetry/kube-state-metrics/README.md), [grafana](../../src/kubernetes/services/telemetry/grafana/README.md), [health](../../src/kubernetes/services/telemetry/health/README.md) |
| `agents` | the two readers that need access to the machine itself. Not AI agents | [node-exporter](../../src/kubernetes/services/agents/node-exporter/README.md), [node-logs](../../src/kubernetes/services/agents/node-logs/README.md) |
| `analytics` | product analytics for the public sites | [openpanel](../../src/kubernetes/services/analytics/openpanel/README.md) |
| `workspace` | where the founder and AI agents plan and write | [kaneo](../../src/kubernetes/services/workspace/kaneo/README.md), [openknowledge](../../src/kubernetes/services/workspace/openknowledge/README.md) |
| `ai` | the model gateway, the MCP door, the AI agents' control plane | [cli-proxy-api](../../src/kubernetes/services/ai/cli-proxy-api/README.md), [agentgateway](../../src/kubernetes/services/ai/agentgateway/README.md), [paperclip](../../src/kubernetes/services/ai/paperclip/README.md) |

There is no "foundations" layer under a "products" layer. Everything depends
on everything, so tools are filed by what they bring. For workloads, storage
and hosts, run `make -s generate VIEW=services`.

The products are `signews-api`, `signews-web`, `jterrazz-web` and `spwn-web`.

## The repositories around this one

The platform is not only this repository. Five others complete it, each with
one job.

```mermaid
flowchart LR
  infra["studio-infrastructure<br/>the platform, the chart"]
  actions["studio-actions<br/>shared pipelines"]
  products["Application repositories"]

  infra -- "publishes the chart" --> actions
  products -- "call" --> actions
  actions -- "deploys them to" --> cluster["The cluster"]
  infra -- "deploys to" --> cluster

  cluster -- "Records" --> prober["studio-prober"]
  prober -- "failures, via Grafana" --> alerts["studio-alerts<br/>Slack messages"]
  cluster -- "Records" --> os["studio-os<br/>the founder's console"]
```

| Repository | Its one job | What links it here |
| --- | --- | --- |
| [studio-actions](https://github.com/jterrazz/studio-actions) | the pipelines every application calls | pins the version and digest of the chart |
| `studio-prober` | runs every health check | lists the Records, by a grant of the [policy](../reference/policy.md) |
| [studio-alerts](https://github.com/jterrazz/studio-alerts) | turns an alert into one Slack message | receives Grafana's webhook |
| `studio-os` | shows the estate to the founder | lists the Records, reads the metrics |
| `studio-ci` | starts disposable runners for private repositories | none: it runs on the agents' Mac ([CI runners](../reference/ci-runners.md)) |

## Where things are in this one

| Path | Holds |
| --- | --- |
| `src/kubernetes/services/`, `src/kubernetes/host/` | the units |
| `src/kubernetes/charts/` | `manifest` renders any unit; `cluster` holds namespaces, permissions and admission |
| `src/kubernetes/policy/` | what the platform grants |
| `src/kubernetes/helmfile.yaml.gotmpl` | derives every release from the folders |
| `src/ansible/` | configures the machine, then runs the helmfile |
| `specs/` | the questions asked of the live platform after every deploy |
| `tools/` | the scripts behind `make` |
| `versions.yaml` | every pinned tool |

## The limits to know

- **When the Mac stops, everything stops**, including what would report it.
  Only a monitor outside the machine can tell ([Alerting](alerting.md)).
- **The volumes and their backups share one disk.** An offsite copy is still
  made by hand ([Data](data.md#what-can-go-wrong)).
