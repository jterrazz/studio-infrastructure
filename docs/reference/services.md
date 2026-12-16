# Services

What runs on the cluster that is not an application, by capability. Each row
is a unit folder under `src/kubernetes/services/`, whose README says what it
is, why it is here and where its boundaries are; its manifest says how it
runs. The helmfile derives every release from these folders, so this table is
the only list, and a folder missing here is a page to fix.

## networking: `services-networking`

| Unit                                                                         | What it is                                                                                     |
| ---------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------- |
| [traefik](../../src/kubernetes/services/networking/traefik/README.md)          | k3s' bundled ingress, in `kube-system`: every route of every unit ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)) |
| [cert-manager](../../src/kubernetes/services/networking/cert-manager/README.md) | the two private zones' wildcard certificates, over DNS-01 ([ADR-001](../decisions/001-certificates-are-issued-over-dns-01.md)) |
| [cloudflared](../../src/kubernetes/services/networking/cloudflared/README.md)  | the public tunnel, one catch-all rule to Traefik's `tunnel` entrypoint ([ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)) |
| [external-dns](../../src/kubernetes/services/networking/external-dns/README.md) | a proxied CNAME for every public route, read off its IngressRoute ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)) |

## secrets: `services-secrets`

| Unit                                                                     | What it is                                                                       |
| ------------------------------------------------------------------------ | -------------------------------------------------------------------------------- |
| [infisical](../../src/kubernetes/services/secrets/infisical/README.md)     | the operator that syncs each unit's own Infisical folder into its Secret ([ADR-036](../decisions/036-the-infisical-tree-mirrors-the-repository.md)) |

## registry: `services-registry`

| Unit                                                         | What it is                                                                                  |
| ------------------------------------------------------------ | ------------------------------------------------------------------------------------------- |
| [zot](../../src/kubernetes/services/registry/zot/README.md)    | `registry.internal.jterrazz.com`: every application's image, the images built here, the chart ([ADR-014](../decisions/014-the-registry-collects-its-own-garbage.md)) |

## telemetry: `services-telemetry`

| Unit                                                                                  | What it is                                                                         |
| ------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| [victoria-metrics](../../src/kubernetes/services/telemetry/victoria-metrics/README.md)  | the metrics store and the scraper of every consenting pod, 30 days ([ADR-005](../decisions/005-telemetry-runs-on-the-victoriametrics-family.md)) |
| [victoria-logs](../../src/kubernetes/services/telemetry/victoria-logs/README.md)        | every pod's output and the OTLP logs, 90 days                                      |
| [victoria-traces](../../src/kubernetes/services/telemetry/victoria-traces/README.md)    | the applications' spans, 30 days                                                   |
| [otel-collector](../../src/kubernetes/services/telemetry/otel-collector/README.md)      | the `telemetry` capability: OTLP in, every pod's log file, out to the three stores and Langfuse |
| [kube-state-metrics](../../src/kubernetes/services/telemetry/kube-state-metrics/README.md) | the state of the cluster's objects as metrics                                   |
| [node-exporter](../../src/kubernetes/services/telemetry/node-exporter/README.md)        | the node's metrics, and the host's freshness files (backup, export)                |
| [health](../../src/kubernetes/services/telemetry/health/README.md) | The public GET /healthz relay, isolated from the Record reader ([ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)) |
| [grafana](../../src/kubernetes/services/telemetry/grafana/README.md)                    | `grafana.internal.jterrazz.com`: every unit's dashboards and rules, alerts to Slack ([ADR-013](../decisions/013-grafana-gets-768mi-and-configmap-only-reach.md)) |
| [platform](../../src/kubernetes/host/README.md)                                     | runs nothing: the dashboards and rules of the node, the cluster and the ingress    |

## analytics: `services-analytics`

| Unit                                                                 | What it is                                                              |
| -------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| [openpanel](../../src/kubernetes/services/analytics/openpanel/README.md) | product analytics: six workloads, a public ingest ([ADR-019](../decisions/019-openpanel-datastores-run-supported-versions.md)) |

## workspace: `services-workspace`

| Unit                                                                         | What it is                                                                    |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| [plan](../../src/kubernetes/services/workspace/plan/README.md)                 | It's a Plan, the project tracker: five workloads                              |
| [openknowledge](../../src/kubernetes/services/workspace/openknowledge/README.md) | the knowledge base, a live clone of `studio-knowledge`, and its MCP server; image built here |

## ai: `services-ai`

| Unit                                                                   | What it is                                                                              |
| ---------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| [paperclip](../../src/kubernetes/services/ai/paperclip/README.md)        | the agents' control plane; the agents run on the agent workstation                                  |
| [cli-proxy-api](../../src/kubernetes/services/ai/cli-proxy-api/README.md) | the `gateway-ai` capability, the AI gateway applications call                         |
| [agentgateway](../../src/kubernetes/services/ai/agentgateway/README.md)    | agentgateway, the one door to every MCP server ([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)) |

## Not here

The applications the estate runs are each in their own repository. The os app
lists them, live, from their Records. The platform names one only in its own
grants ([architecture](../concepts/architecture.md#the-platform-knows-an-application-by-its-grants-and-its-records)).
