# The manual

Everything this repository knows about itself: one cluster on one machine,
the services it runs, the contract applications deploy through, and what to
do when something breaks. Each page owns one subject and nothing is written
twice. What the project is and why it exists is the README at the root of
the repository.

## How the manual is organised

Four kinds of page, each answering a different need (the Diátaxis
framework), plus the decision records.

| Section | You want to | The page gives you |
| --- | --- | --- |
| [Start](#start) | learn, by doing | a guided path with a result at the end |
| [Concepts](#concepts) | understand | the why: forces, trade-offs, what was rejected, what can go wrong |
| [Guides](#guides) | get a task done | numbered steps and a proof at the end |
| [Reference](#reference) | look something up | dry, complete tables, generated from the tree where a source exists |
| [Decisions](decisions/) | know why a choice was made | one record per decision, revised in place |

Every service also has a README in its own folder, under
`src/kubernetes/services/<capability>/<service>/`: what the tool is, why it
is here, where it stops, and the reason for each of its alerts.
[Services](reference/services.md) lists them.

## Reading paths

- **New here.** [A tour of the estate](start/tour.md), then
  [Principles](concepts/principles.md) and
  [Architecture](concepts/architecture.md), then
  [Your first change](start/first-change.md).
- **Shipping an application.** [The boundary](concepts/boundary.md),
  [Add an application](guides/add-an-application.md),
  [the deploy contract](reference/deploy-contract.md),
  [the manifest](reference/manifest.md).
- **Changing the platform.** [Units](concepts/units.md),
  [Sharing](concepts/sharing.md), [Develop](guides/develop.md),
  [Test](guides/test.md), [Release](guides/release.md).
- **Something is broken.** [Respond to an alert](guides/respond-to-an-alert.md),
  [Operate](guides/operate.md), the [alert catalogue](reference/alerts.md),
  then the README of the unit named in the alert.

## By domain

The same pages, grouped by the part of the system they describe.

| Domain | Understand | Do | Look up |
| --- | --- | --- | --- |
| The whole | [Principles](concepts/principles.md), [Architecture](concepts/architecture.md) | [Tour](start/tour.md), [First change](start/first-change.md) | [Glossary](reference/glossary.md) |
| Units and the contract | [Units](concepts/units.md), [The boundary](concepts/boundary.md), [Sharing](concepts/sharing.md) | [Add a service](guides/add-a-service.md), [Add an application](guides/add-an-application.md) | [Manifest](reference/manifest.md), [Records](reference/records.md), [Deploy contract](reference/deploy-contract.md), [Dockerfile](reference/dockerfile.md), [Policy](reference/policy.md), [Services](reference/services.md) |
| Names | [Names](concepts/names.md) | [Rename a host](guides/rename-a-host.md) | [Names](reference/names.md), [Hosts](reference/hosts.md) |
| The machine | [The node](concepts/node.md) | [Operate](guides/operate.md), [Repave the cluster](guides/repave-the-cluster.md), [Run a migration window](guides/run-a-migration-window.md), [Emergency access](guides/emergency-access.md) | [Versions](reference/versions.md) |
| Traffic and protection | [Networking](concepts/networking.md), [Connections](concepts/connections.md), [Security](concepts/security.md) | [Rename a host](guides/rename-a-host.md) | [Hosts](reference/hosts.md), [Policy](reference/policy.md) |
| Secrets | [Secrets](concepts/secrets.md) | [Rotate a credential](guides/rotate-a-credential.md) | [Secrets](reference/secrets.md) |
| Data | [Data](concepts/data.md) | [Back up and restore](guides/back-up-and-restore.md), [Upgrade a datastore](guides/upgrade-a-datastore.md) | [Services](reference/services.md) |
| Delivery | [Delivery](concepts/delivery.md) | [Develop](guides/develop.md), [Test](guides/test.md), [Release](guides/release.md) | [CI](reference/ci.md), [Versions](reference/versions.md), [External pairs](reference/external-pairs.md) |
| Telemetry and health | [Telemetry](concepts/telemetry.md), [Health](concepts/health.md) | [Add a check](guides/add-a-check.md) | [Records](reference/records.md), [Objectives](reference/slo.md) |
| Alerts | [Alerting](concepts/alerting.md) | [Add an alert](guides/add-an-alert.md), [Respond to an alert](guides/respond-to-an-alert.md), [Connect alert monitors](guides/connect-alert-monitors.md) | [Alert catalogue](reference/alerts.md), [Objectives](reference/slo.md) |
| AI doors | [Gateways](concepts/gateways.md) | [Expose an MCP](guides/expose-an-mcp.md) | [Hosts](reference/hosts.md) |
| Consoles and accounts | [Outside the repository](concepts/outside.md) | [Rotate a credential](guides/rotate-a-credential.md), [Connect alert monitors](guides/connect-alert-monitors.md) | [External pairs](reference/external-pairs.md), [Secrets](reference/secrets.md) |

## Start

| Page | You end up with |
| --- | --- |
| [A tour of the estate](start/tour.md) | A mental model: one request, one deploy and one alert followed end to end |
| [Your first change](start/first-change.md) | The working loop: edit a manifest, run the gates, read what it would change |

## Concepts

| Page | Explains |
| --- | --- |
| [Principles](concepts/principles.md) | The situation, the ten rules that follow from it, how decisions are made |
| [Architecture](concepts/architecture.md) | The whole in one picture: three levels, seven capabilities, four layers |
| [Units](concepts/units.md) | One folder, one manifest, one chart: the contract everything runs through |
| [Names](concepts/names.md) | The grammar, the hostname rule, and the exceptions kept on purpose |
| [Sharing](concepts/sharing.md) | The six families of shared files and the rule that places a new one |
| [The boundary](concepts/boundary.md) | What the platform may know of an application: grants down, Records up |
| [The node](concepts/node.md) | The machine: a VM on a Mac, how it is configured, what that costs |
| [Networking](concepts/networking.md) | The two ways in, the zones, who owns each DNS record and certificate |
| [Connections](concepts/connections.md) | Flows by two-sided consent, contracts, the catalog, routes |
| [Edge security](concepts/edge-security.md) | Which requests Cloudflare can block before the tunnel |
| [Security](concepts/security.md) | Each gate, where it is enforced, what proves it, what it does not cover |
| [Secrets](concepts/secrets.md) | The Infisical tree, the three ways a secret travels, the one irreplaceable key |
| [Data](concepts/data.md) | Where the bytes are, how they outlive the cluster, what is disposable |
| [Delivery](concepts/delivery.md) | The two roads to production and what a chart version means |
| [Telemetry](concepts/telemetry.md) | The path of a signal, dashboards as files, one audience per dashboard |
| [CI runners](concepts/ci-runners.md) | Private job capacity, Actions allowance and the CI snapshot |
| [Health](concepts/health.md) | Probes and checks, Records, the prober, the public verdict |
| [Alerting](concepts/alerting.md) | The philosophy, the four layers, severity, routing, who watches the watcher |
| [Gateways](concepts/gateways.md) | The model gateway and the MCP door, and why nothing goes around them |
| [Outside the repository](concepts/outside.md) | Each console: what is configured there, under which name, and why |

## Guides

| Page | The task |
| --- | --- |
| [Develop](guides/develop.md) | Make a change: the loop, what it owes, the conventions, the docs gates |
| [Test](guides/test.md) | Prove a change: tree-side checks, the upgrade test, the platform contract |
| [Release](guides/release.md) | Get a change to the cluster: the pipeline, the chart, images |
| [Check the edge](guides/check-the-edge.md) | Preview a Cloudflare policy change and prove it live |
| [Operate](guides/operate.md) | Reach the cluster and find the cause of a symptom |
| [Add a service](guides/add-a-service.md) | Bring a third-party tool onto the platform |
| [Add an application](guides/add-an-application.md) | Bring the founder's code onto the cluster |
| [Add a check](guides/add-a-check.md) | Declare one more fact the prober verifies |
| [Add an alert](guides/add-an-alert.md) | Choose the layer, write the rule or check, test it, document its why |
| [Respond to an alert](guides/respond-to-an-alert.md) | Triage, act, confirm recovery |
| [Connect alert monitors](guides/connect-alert-monitors.md) | The founder's setup of external monitors, heartbeats and channels |
| [Expose an MCP](guides/expose-an-mcp.md) | Make a server a tool agents reach through the gateway |
| [Rename a host](guides/rename-a-host.md) | Change a hostname without breaking a client |
| [Back up and restore](guides/back-up-and-restore.md) | Snapshots, nightly exports, the drill, restoring each engine |
| [Upgrade a datastore](guides/upgrade-a-datastore.md) | Move a database across a major version by dump and restore |
| [Rotate a credential](guides/rotate-a-credential.md) | Replace a secret, a token or the registry password |
| [Repave the cluster](guides/repave-the-cluster.md) | Destroy the VM and rebuild it around the data |
| [Emergency access](guides/emergency-access.md) | Recover access during a network, GitHub or Infisical outage |
| [Run a migration window](guides/run-a-migration-window.md) | Move what every unit names at once, with the way in kept up |

## Reference

| Page | Lists | Source |
| --- | --- | --- |
| [Glossary](reference/glossary.md) | The fixed vocabulary, one word one meaning | written |
| [Manifest](reference/manifest.md) | Every key of a `manifest.yaml` | the chart's schema |
| [Names](reference/names.md) | Every naming pattern with a worked example | `names.yaml` |
| [Hosts](reference/hosts.md) | Every hostname, its zone, its unit | the manifests and the policy |
| [k3s controls](reference/k3s-controls.md) | CIS controls and exceptions on the single node | Node and policy specs |
| [Policy](reference/policy.md) | What each application is granted | `policy/` |
| [Services](reference/services.md) | What runs, by capability | the manifests |
| [Secrets](reference/secrets.md) | Every secret, where it lives, who reads it | the manifests and the deploy list |
| [Versions](reference/versions.md) | Every pinned tool | `versions.yaml` |
| [Alert catalogue](reference/alerts.md) | Every rule and check, with its why | the rules, the Records, the unit READMEs |
| [Objectives](reference/slo.md) | The public journeys and their request budgets | written |
| [Records](reference/records.md) | The Record: its shape, its writer, its readers | written |
| [Deploy contract](reference/deploy-contract.md) | What an application's repository owes and receives | written |
| [Dockerfile](reference/dockerfile.md) | The image an application ships | written |
| [CI](reference/ci.md) | The workflows and what triggers each | written |
| [External pairs](reference/external-pairs.md) | The few facts half outside the repository | written |

Generated pages are rewritten by `make generate` and
`make generate`, and `make check` fails when one is behind its
source.

## Decisions

The records are in [decisions/](decisions/), numbered in the order they were
taken, beside their mold. A record states what holds today and is revised in
place with a dated line; one that was replaced says by which.
