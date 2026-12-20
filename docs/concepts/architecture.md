# Architecture

One machine runs everything the studio serves: three public products, the
tools the founder and his agents work in, and the telemetry that watches
both. This page is the shape of the whole and the reason for each boundary.
Every part has its own page, linked where it appears.

> **For:** a reader who has never seen the estate. **Before:**
> [Principles](principles.md). **Next:** [Units](units.md), then
> [The tour](../start/tour.md) to follow one request end to end.

## Why it exists

A fleet of small applications needs somewhere to run, a way to be reached, a
place for its secrets and its data, and a way to know it works. The usual
answer is a cloud account per concern. Here it is one k3s cluster on one Mac,
configured by this repository, where an application joins by
shipping one file instead of being registered by hand.

## The whole in one picture

```mermaid
flowchart TB
  visitor(["Visitors"]) --> edge["Cloudflare edge"]
  people(["Founder, agents, CI"]) --> tailnet["Tailnet"]

  subgraph mac["The cluster Mac"]
    subgraph node["The node: an OrbStack VM"]
      subgraph k3s["k3s"]
        tunnel["cloudflared"] --> traefik["Traefik"]
        traefik --> services["Services, by capability"]
        traefik --> applications["Applications"]
      end
    end
    disk[("~/.local/share/studio-infrastructure: volumes, backups")]
  end

  edge -- "tunnel dialled from inside" --- tunnel
  tailnet -- "private HTTPS" --> traefik
  tailnet --> api["k3s API on the node (6443)"]
  tailnet --> ssh["sshd on the node (22)"]
  services --- disk
  applications --- disk
```

Nothing listens on a public address. Public traffic arrives through a tunnel
the cluster dials out, private traffic over the tailnet, and the data lives on
the Mac's disk so that the VM can be destroyed and rebuilt around it.

## Three levels

Everything that exists in the estate sits at one of three levels. The same
three words name its folder, its namespace, its secrets folder and its Grafana
folder ([Names](names.md)).

| Level | What it is | Where it is declared | Who deploys it |
| --- | --- | --- | --- |
| **Host** | what no single service owns: the node, the cluster, the ingress seen as one | `src/kubernetes/host/`, and the Ansible host layer | this repository |
| **Services** | third-party tools, filed by the capability they bring | `src/kubernetes/services/<capability>/<service>/` | this repository, on merge to `main` |
| **Applications** | the founder's own code | each application's repository, `.infrastructure/` | that repository's CI, as its own identity |

Host and services together are the **platform**: this repository. The
platform plus the applications is the **estate**. The line between a service
and an application is ownership of the code, not importance
([ADR-037](../decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)):
the alert relay and the prober are applications, because the founder wrote
them.

## Eight capabilities

A capability is what the cluster offers, and it is the folder above a service
([ADR-032](../decisions/032-a-capability-is-the-one-name-of-a-platform-service.md)).
Each service gets its own namespace. Traefik and its middlewares live in `kube-system`.

| Capability | Brings | Services |
| --- | --- | --- |
| `networking` | the two ways in, names and certificates | traefik, cloudflared, external-dns, cert-manager |
| `secrets` | each unit's secrets, synced from Infisical | infisical |
| `registry` | the images and the published chart | zot |
| `telemetry` | metrics, logs, traces, dashboards, alerts, the public verdict | victoria-metrics, victoria-logs, victoria-traces, otel-collector, kube-state-metrics, grafana, health |
| `agents` | one privileged namespace per node agent | node-exporter, node-logs |
| `analytics` | product analytics for the public sites | openpanel |
| `workspace` | where the founder and agents plan and write | kaneo, openknowledge |
| `ai` | the model gateway, the MCP door, the agent control plane | cli-proxy-api, agentgateway, paperclip |

There is no layer of "foundations" under "products". Everything depends on
everything, so things are filed by what they bring. Each service's own page is
the README of its folder; the generated list is
[Services](../reference/services.md).

The applications today are `signews-api`, `signews-web`, `jterrazz-web`,
`spwn-web`, and three that complete the platform from outside it:
`studio-prober` (runs every health check), `studio-alerts` (relays alerts to
Slack) and `studio-os` (the founder's console on the estate).

## One contract for everything that runs

Every service and every application is a **unit**: one folder, one
`manifest.yaml`, rendered by one chart. The manifest declares what runs, what
it stores, who it talks to and what healthy means. The chart derives the rest:
namespace, secrets folder, routes, certificates, network policies, probes and
a Record that describes the unit to its readers.

```mermaid
flowchart LR
  manifest["manifest.yaml<br/>one per unit"] --> chart["charts/manifest"]
  chart --> objects["Workloads, volumes,<br/>routes, policies, Secret"]
  chart --> record["Record"]
  record --> prober["studio-prober<br/>runs the checks"]
  record --> os["studio-os<br/>shows the estate"]
```

The chart is published, so an application's CI renders exactly what this
repository's deploy renders. [Units](units.md) explains the contract;
[The boundary](boundary.md) explains what the platform may know of an
application.

## Four layers of deployment

A change reaches the machine through the layer that owns it.

| Layer | Covers | Applied by |
| --- | --- | --- |
| Node | the VM itself: packages, firewall, DNS, tailnet, k3s, backups | Ansible `host.yml`, from the Mac |
| Cluster | namespaces, RBAC, admission policies, the Record CRD | the `cluster` chart, first helmfile pass |
| Services | manifest releases and upstream charts | the helmfile, run by CI on merge |
| Applications | each application's own release | its own CI, through the published chart |

The helmfile names no service: it reads the tree and derives releases from each
folder, in dependency passes
([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)).
The full path of a change, from pull request to verified deploy, is
[Delivery](delivery.md).

## The concerns, and where each is explained

| Concern | The idea in one line | Page |
| --- | --- | --- |
| The machine | a VM whose existence is the only state | [The node](node.md) |
| Traffic | a tunnel for the public, the tailnet for the rest | [Networking](networking.md) |
| Flows | a flow exists when both ends consent | [Connections](connections.md) |
| Protection | each gate enforced once, proved once | [Security](security.md) |
| Secrets | a tree that mirrors the repository | [Secrets](secrets.md) |
| Data | volumes outlive the cluster, exported every night | [Data](data.md) |
| Signals | three stores, one collector, dashboards as files | [Telemetry](telemetry.md) |
| Health | a unit says what healthy means, one prober checks | [Health](health.md) |
| Alerts | a message is a request for action | [Alerting](alerting.md) |
| AI doors | one gateway for models, one for MCP servers | [Gateways](gateways.md) |

## What was rejected

- **A second target.** A rented server ran this stack until autumn 2026.
  Keeping both meant a `target` branch in every role. The Mac is the only
  target, and bringing a rented one back is a documented exception
  ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).
- **A chart per kind of workload.** Two charts, one for applications and one
  for platform services, described the same things twice and drifted
  ([ADR-010](../decisions/010-every-workload-renders-through-two-charts.md),
  superseded by ADR-033).
- **A central registry of applications.** A list of applications in this
  repository would have to change at every deploy of another repository. The
  platform holds grants, the cluster holds Records, nothing holds a copy.

## What can go wrong

- **The Mac stops.** Everything stops with it: on 15 December 2026 an
  under-voltage reset took the estate offline for about 22 minutes. Only an
  external monitor can report that ([Alerting](alerting.md)).
- **The disk is shared.** Losing the disk can destroy both the volumes
  and their scheduled backups. Check the [recovery limits](data.md#what-can-go-wrong).
- **A provider and its consumer move apart.** During the cutover an
  application called a renamed service for three hours. Units that depend on
  each other switch in the same window
  ([Rename a host](../guides/rename-a-host.md)).

## Where it lives

| Path | Holds |
| --- | --- |
| `src/ansible/` | the node layer, then the play that runs the helmfile |
| `src/kubernetes/helmfile.yaml.gotmpl` | every platform release, derived from the tree |
| `src/kubernetes/charts/` | `cluster` and `manifest` |
| `src/kubernetes/policy/` | what the platform grants applications |
| `src/kubernetes/host/`, `src/kubernetes/services/` | the units |
| `tools/` | deploy, generate, render, back up, drill |
| `specs/` | the platform contract, run against the live cluster |
