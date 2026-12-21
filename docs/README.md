# The manual

The repository's README says what this project is. This map says where
everything else is written. Each subject has one page, and each page has
one row below.

**New here?** Read [the tour](start/tour.md), then
[Principles](concepts/principles.md) and
[Architecture](concepts/architecture.md). The concepts then read in order,
like a book: every page links the next.

**Kinds of page.** A *concept* explains how a thing works and why. A *guide*
is a procedure that ends on a proof. A *reference* is for looking something
up. A [*decision*](decisions/) records one choice and its reason. What one
tool is for, and what to do about its alerts, is the README in its own folder
under `src/kubernetes/services/`.

## Start

| Page | You end up with |
| --- | --- |
| [A tour of the estate](start/tour.md) | A request, a deploy and a failure, each followed end to end |
| [Your first change](start/first-change.md) | The working loop, practised without a cluster |

## The whole

| Page | Answers |
| --- | --- |
| [Principles](concepts/principles.md) | Which situation forced these choices, and the ten rules that follow |
| [Architecture](concepts/architecture.md) | What exists, how it fits together, which repository owns what |
| [Glossary](reference/glossary.md) | What a word means here |

## Run

*What runs, where, and under which name?*

| | |
| --- | --- |
| **Understand** | [The node](concepts/node.md): the machine · [Units](concepts/units.md): the one shape of everything that runs · [Names](concepts/names.md): how every name is derived |
| **Do** | [Add a service](guides/add-a-service.md) · [Add an application](guides/add-an-application.md) · [Repave the cluster](guides/repave-the-cluster.md) |
| **Look up** | [Manifest](reference/manifest.md): every key · [Dockerfile](reference/dockerfile.md): what an image owes · [Names and hosts](reference/names.md): every pattern |
| **Decided in** | [One machine](decisions/004-one-orbstack-vm-is-the-only-target.md) · [k3s on SQLite](decisions/007-k3s-runs-single-node-on-sqlite.md) · [One manifest per unit](decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md) · [Service or application](decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md) · [Names](decisions/045-names-and-paths-follow-one-grammar.md) |

## Reach

*Who can talk to what?*

| | |
| --- | --- |
| **Understand** | [Networking](concepts/networking.md): the two ways in · [Connections](concepts/connections.md): flows by consent · [Gateways](concepts/gateways.md): the doors to models and tools |
| **Do** | [Expose an MCP server](guides/expose-an-mcp.md) · [Rename a host](guides/rename-a-host.md) · [Check the edge](guides/check-the-edge.md) |
| **Look up** | [Policy](reference/policy.md): what the platform grants |
| **Decided in** | [The tunnel](decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md) · [The tailnet gate](decisions/003-traefiks-service-is-the-tailnet-gate.md) · [Default deny](decisions/011-every-namespace-is-default-deny.md) · [Two-sided consent](decisions/034-a-flow-exists-when-both-sides-consent.md) · [One MCP door](decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md) |

## Protect

*What must never leak, and what must never be lost?*

| | |
| --- | --- |
| **Understand** | [Security](concepts/security.md): every gate, its proof, its limits · [Secrets](concepts/secrets.md): who can read what · [Data](concepts/data.md): where the bytes are and how they survive |
| **Do** | [Back up and restore](guides/back-up-and-restore.md) · [Rotate a credential](guides/rotate-a-credential.md) · [Upgrade a datastore](guides/upgrade-a-datastore.md) · [Emergency access](guides/emergency-access.md) |
| **Look up** | [Secrets](reference/secrets.md): every key and its reader · [Outside the repository](reference/outside.md): what is set in a console · [k3s controls](reference/k3s-controls.md): the CIS assessment |
| **Decided in** | [No public inbound path](decisions/006-the-host-has-no-public-inbound-path.md) · [Nightly exports](decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md) · [The Infisical tree](decisions/036-the-infisical-tree-mirrors-the-repository.md) · [What an application may write](decisions/039-an-application-writes-only-what-its-own-manifest-renders.md) · [One identity, a risk accepted](decisions/049-one-infisical-identity-reads-the-whole-tree.md) |

## Change

*How does a change reach production?*

| | |
| --- | --- |
| **Understand** | [Delivery](concepts/delivery.md): the two roads · [The boundary](concepts/boundary.md): what the platform may know of an application · [Sharing](concepts/sharing.md): where a shared fact goes |
| **Do** | [Develop](guides/develop.md) · [Test](guides/test.md) · [Release](guides/release.md) · [Run a migration window](guides/run-a-migration-window.md) |
| **Look up** | [Deploy contract](reference/deploy-contract.md): what an application owes and gets · [CI](reference/ci.md): every workflow · [CI runners](reference/ci-runners.md): private job capacity · [Versions](reference/versions.md): every pin |
| **Decided in** | [One helmfile](decisions/009-one-helmfile-declares-every-platform-release.md) · [Deploying by identity](decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md) · [The rehearsal](decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md) · [Grants and Records](decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md) · [Six families of files](decisions/043-sharing.md) |

## Observe

*How do we know it works?*

| | |
| --- | --- |
| **Understand** | [Telemetry](concepts/telemetry.md): the path of a signal · [Health](concepts/health.md): what healthy means and who checks · [Alerting](concepts/alerting.md): what deserves a message |
| **Do** | [Respond to an alert](guides/respond-to-an-alert.md) · [Operate](guides/operate.md) · [Add a check](guides/add-a-check.md) · [Add an alert](guides/add-an-alert.md) · [Connect alert monitors](guides/connect-alert-monitors.md) |
| **Look up** | [Alerts](reference/alerts.md): the catalogue · [Records](reference/records.md): what a unit publishes · [Objectives](reference/slo.md): the public request budgets |
| **Decided in** | [The VictoriaMetrics family](decisions/005-telemetry-runs-on-the-victoriametrics-family.md) · [One audience per dashboard](decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md) · [One prober](decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md) · [Only what calls for action](decisions/044-only-actionable-service-failures-notify.md) |

## Work in progress

Open work, owners and deadlines live in the private Infrastructure project in
Kaneo, never here. The manual describes what is true today.
