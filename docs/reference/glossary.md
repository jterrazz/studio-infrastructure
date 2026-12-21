# Glossary

The fixed vocabulary of this repository: one word, one meaning. For a reader
who meets a term in a page, a manifest or a commit and wants its exact sense.
Each entry links to the page that explains it.

## Levels and places

| Word | The one meaning | Not to be used for |
| --- | --- | --- |
| **node** | the machine that runs k3s: today an OrbStack VM on the cluster Mac ([Node](../concepts/node.md)) | "host" in the sense of a machine |
| **host** | the level of the tree for what no single service owns: the node, the cluster and the ingress. Folder `src/kubernetes/host/`, namespace `host`, Infisical `/host`, Grafana `Host` | a domain name; say hostname |
| **cluster** | k3s and what the `cluster` chart installs in it | the Mac |
| **platform** | the host level plus the services: what this repository deploys | the applications |
| **estate** | the platform plus the applications | |
| **unit** | one folder, one `manifest.yaml`, one identity: a `Host`, a `Service` or an `Application` ([Units](../concepts/units.md)) | a pod or a workload |
| **service** | a unit that runs a third-party tool, in this repository | a Kubernetes Service; write Service of Kubernetes when that is meant |
| **application** | a unit that runs the founder's code, in its own repository | "app" in a key, a file name or a policy |
| **capability** | the folder above a service, which names its namespace and secrets folder: `networking`, `secrets`, `registry`, `telemetry`, `agents`, `analytics`, `workspace`, `ai` ([Architecture](../concepts/architecture.md#what-runs)) | the name a consumer asks for; that is a contract |
| **contract** | what a consumer asks for by name and a provider answers: `cli-proxy-api`, `telemetry`; also any shape two parties must read alike ([Sharing](../concepts/sharing.md)) | the software that provides it |
| **instance** | an application in one environment: `signews-api-prod` | |
| **environment** | `prod` or `staging`, a closed list ([Policy](policy.md)) | |
| **hostname** | a DNS name a route answers at ([Names and hosts](names.md#hosts)) | |
| **agent** | an AI agent. The `agents` capability is the exception: it holds node agents, which read the machine | |
| **founder** | the one person who owns and runs the studio | |

## The contract between units

| Word | Meaning |
| --- | --- |
| **manifest** | the unit's `manifest.yaml`, under one strict schema ([Manifest](manifest.md)) |
| **workload** | one key of `runtime`: a Deployment, or a CronJob when it has a schedule |
| **connection** | one entry of `connections.exposes`: something the unit offers, by name |
| **exposes, consumes** | the two halves of a flow: what a unit offers and to whom, and what it uses ([Connections](../concepts/connections.md)) |
| **consent** | a flow exists only when the provider's `to` and the consumer's `consumes` both name it. The two halves are never generated from each other |
| **grant** | a line by which the platform gives someone a right: a host, the reading of Records ([Policy](policy.md)) |
| **Record** | the custom resource a unit publishes about itself, written by the chart, listed by the prober and Studio OS ([Records](records.md)) |
| **catalog** | the Records of every Service, frozen in the published chart so a render needs no cluster |
| **context** | what the deployer hands the chart beside the manifest: environment, image digest, files |
| **probe** | the kubelet's question about a container: restart it, send it traffic ([Health](../concepts/health.md)) |
| **check** | the prober's question about a unit: should someone be told. `service` when the unit is down without it, `detail` when it explains why. Both notify |
| **rule** | a Grafana alert rule, a file of a unit's `telemetry/alerts/` ([Alerting](../concepts/alerting.md)) |
| **verdict** | the public answer of `health.jterrazz.com/healthz`: every critical service check holds, on fresh data |

## Names and hosts

| Word | Meaning |
| --- | --- |
| **grammar** | `files/names.yaml` in the manifest chart: the patterns every derived name comes from ([Names](names.md)) |
| **zone** | a wildcard domain that decides who reaches a host: `internal` and `staging` for the tailnet, anything else public |
| **tailnet** | the founder's Tailscale network: the only way to a private host, the node and the API server ([Networking](../concepts/networking.md)) |
| **tunnel** | the outbound Cloudflare connection public traffic arrives through |
| **twin, retired host** | a second `exposes` entry that keeps a former hostname served while its clients move, named `retired-<label>`, removed once it counts no request ([Rename a host](../guides/rename-a-host.md)) |
| **gateway** | one of the two doors of the `ai` capability: `cli-proxy-api` for models, `agentgateway` for MCP servers ([Gateways](../concepts/gateways.md)) |

## Files and families

| Word | Meaning |
| --- | --- |
| **family** | one of the six kinds of shared file: Policy, Contract, Declaration, Mechanism, Derived, Proof ([Sharing](../concepts/sharing.md)) |
| **derived, generated** | computed from another file and never edited; a committed copy under `generated/` has a drift check. Read reference views on demand with `make generate VIEW=…` |
| **upstream** | the third-party project behind a service; `upstream/` holds files in its own format |
| **telemetry** | metrics, logs and traces, and a unit's `telemetry/` folder of Grafana files ([Telemetry](../concepts/telemetry.md)) |
| **hazard, invariant, value, outside** | the four comment markers of the tree: what breaks if touched, what always holds, why a number is what it is, what depends on something external ([Develop](../guides/develop.md)) |

## Running and proving

| Word | Meaning |
| --- | --- |
| **host layer, platform layer** | the two Ansible playbooks: `host.yml` configures the node, `platform.yml` deploys the releases ([Delivery](../concepts/delivery.md)) |
| **pass** | one of the helmfile's ordered steps: `cluster`, `operators`, `claims`, then everything else |
| **repave** | deleting and rebuilding the node while the data directory stays ([Repave the cluster](../guides/repave-the-cluster.md)) |
| **snapshot, export** | the monthly archive of Mac volumes except registry and OAuth state, and the nightly export of eligible volumes ([Data](../concepts/data.md)) |
| **drill** | restoring exports into throwaway containers and comparing row counts |
| **vantage** | where a test stands: the tailnet or the internet. The platform contract runs from both ([Test](../guides/test.md)) |
| **platform contract** | the TypeScript suite under `specs/`, run against the live cluster |
| **upgrade test** | the real platform playbook on a throwaway k3d cluster, base tree then the change ([CI](ci.md)) |
| **Check, Deploy, Verify, Watch** | the stages of the pipeline; Watch is also the daily run ([CI](ci.md)) |
