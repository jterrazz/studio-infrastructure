# The manual

Everything this repository knows about itself: one cluster on one machine, the
services it runs, the chart applications deploy through, and what breaks. Each
page owns its subject; nothing here is written twice. New here: read
[architecture](concepts/architecture.md), then the concept your change
touches.

## Concepts

| Page                                     | Holds                                                                                    |
| ---------------------------------------- | ---------------------------------------------------------------------------------------- |
| [architecture](concepts/architecture.md) | The capability rule, units and their folder, who does what, the layers, traffic, names   |
| [sharing](concepts/sharing.md)           | The six families, who owns a shared fact and where its proof belongs                     |
| [connections](concepts/connections.md)   | Who may talk to whom: two-sided consent, the words, capabilities, the catalog, routes    |
| [alerting](concepts/alerting.md) | Who receives each signal and what a heartbeat proves |
| [health](concepts/health.md)             | Probes and checks, the path of a check, and the boundaries of each role                  |
| [mcp](concepts/mcp.md)                   | The one MCP door: who declares what, client identity, what it does not do                |
| [security](concepts/security.md)         | The boundary gate by gate: where each is enforced, why, and what proves it               |

## Guides

| Page                                                | Holds                                                                               |
| --------------------------------------------------- | ----------------------------------------------------------------------------------- |
| [Add an alert](guides/add-an-alert.md) | Choose a signal, test the threshold and verify the owner |
| [Respond to an alert](guides/respond-to-an-alert.md) | Triage a failure and confirm recovery |
| [Connect alert monitors](guides/connect-alert-monitors.md) | Set up public checks, heartbeats, Slack and email |
| [develop](guides/develop.md)                        | How a change is made: what it owes, the config rules, the conventions, DNS          |
| [test](guides/test.md)                              | What proves a change: the tree-side checks, the upgrade test, the platform contract |
| [release](guides/release.md)                        | How a change reaches the cluster: the platform, the chart, images, telemetry files  |
| [operate](guides/operate.md)                        | Troubleshooting, repaving, backups, exports and restores, rotations                 |
| [add-a-service](guides/add-a-service.md)            | A third-party tool joins the platform                                               |
| [add-an-application](guides/add-an-application.md)  | The founder's code joins the cluster                                                |
| [add-a-check](guides/add-a-check.md)                | A unit declares one more fact the prober checks                                     |
| [expose-an-mcp](guides/expose-an-mcp.md)            | An MCP server becomes a tool the agents reach through the gateway                   |
| [resurrect-hetzner](guides/resurrect-hetzner.md)    | How to bring a rented target back from git history                                  |

## Reference

| Page                                                | Holds                                                         |
| --------------------------------------------------- | ------------------------------------------------------------- |
| [alerts](reference/alerts.md) | Generated index of rules, checks and runbooks |
| [slo](reference/slo.md) | Public journeys, request budgets and external availability |
| [manifest](reference/manifest.md)                   | Every key of a `manifest.yaml`, read off the schema           |
| [records](reference/records.md)                     | The Record: its shape, who writes it, who may list it         |
| [services](reference/services.md)                   | What runs on the cluster that is not an application, by capability |
| [deploy-contract](reference/deploy-contract.md)     | What an application's repository owes and gets back           |
| [dockerfile](reference/dockerfile.md)               | The image an application ships: stages, runtime, uid, entrypoint |
| [secrets](reference/secrets.md)                     | The Infisical tree: every secret, where it lives, who reads it |
| [ci](reference/ci.md)                               | The four workflows and what triggers each                     |
| [hand-synced-pairs](reference/hand-synced-pairs.md) | The facts written down twice, each with what catches a drift  |

The decisions stand in [decisions/](decisions/), numbered and chronological,
beside their mold `_template.md`; one that is superseded says by which. What a
chart renders is its README under `src/kubernetes/charts/`; what a service is,
why it is here and where it stops is the README in its folder.
