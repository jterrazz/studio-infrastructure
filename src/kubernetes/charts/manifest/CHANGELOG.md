# Manifest chart

## 8.4.1

Check the full service identity inline in the chart tests. The templates and catalog are unchanged.

## 8.4.0

The catalog lists the metrics external-dns and OpenPanel's worker offer to VictoriaMetrics.

## 8.3.0

The catalog lists the metrics cloudflared offers to VictoriaMetrics.

## 8.2.0

Admit Studio OS on the Studio MCP endpoint. A separate production grant
selects applications that receive a short-lived gateway credential.

## 8.1.1

Clarify why both OpenTelemetry environment attributes are set. Rendered workloads are unchanged.

## 8.1.0

MCP checks can require exact tool names in a single listing.

## 8.0.0

Remove the HTTP dashboard template. Drop the application dashboard file
when Ingress covers its routes. Studio OS reads hosts from the Record.

## 7.4.0

OpenPanel and Paperclip declare private MCP paths for agentgateway.

## 7.3.0

Kaneo declares its private MCP connection to agentgateway pending OAuth consent.

## 7.2.0

A Service syncs only its declared keys and rendered entries. Operator and founder
credentials can share its Infisical folder without reaching the workload Secret.

## 7.1.0

The workspace tracker is Kaneo. Its private web route serves the API on the same host.

## 7.0.0

Consumers of `cli-proxy-api` must read `OPENAI_BASE_URL` (including `/v1`) and
`OPENAI_API_KEY`. The latter is a public placeholder for SDK clients.

## 6.0.0

The model contract follows the tool. Consumers must request `cli-proxy-api`.

## 5.0.0

A service runs in <capability>-<service>. Connections name individual services.
Applications use the new operator namespace and the catalog supplies the metrics read URL.

## 4.0.1

The values schema now compiles with Ajv 8 in strict mode.
The existing deployment fixtures keep their rendered objects.

The catalog moves the exporter and the pod log reader into services-agents.
The telemetry endpoint and the application contract stay the same.

## 4.0.0

Application containers and startup tasks run with a read-only root.
The chart mounts a 256 MiB emptyDir at /tmp. Persistent data stays on declared volumes.

The package exposes a projection of the service catalog. Render the
HTTP service dashboard from a description and the release identity.
The public Record schema and the release objects keep their shapes.

## 3.0.2

The embedded catalog records prometheus-node-exporter chart 6.0.1.

## 3.0.1

An Application exposes only its declared ports. Grafana calls the alert relay on
8080. The chart derives each rule group's name from its file and rejects any
explicit name, including one that repeats the file name.

## 3.0.0

The Host has its own identity. Application namespaces always include the environment. Every volume requires an existing directory.

## 2.x

### 2.0.0

2.0.0, the first version published: 1.0.0 was pinned by studio-actions while the chart
still moved, and never published; a pin of it names content that never existed.

### 2.1.0

2.1.0 adds `connections.clients` and `smoke: false` on an mcp entry (ADR-038), and the
catalog's tracker `mcp` and mcp-gateway `metrics`; an application on 2.0.0 renders as before.

### 2.2.0

2.2.0 derives the Grafana folder from the unit, nested as the tree is (Services/<capability>/
<service>, Applications/<app>), for dashboards and rule groups alike; a group's `folder` is
replaced, and one that is not the unit's own flat name fails (ADR-041).

### 2.3.0

2.3.0 adds `context.level: host`, the host level of the tree (src/kubernetes/host/), whose
Grafana folder is `Host`, as Infisical's /host; the catalog loses the host unit, which exposes
nothing. An application on 2.2.0 renders as before: its deployer sets no level (ADR-041).
2.3.0 also says no name twice under a folder that names the unit: a dashboard is titled
`<Kind>` (in Grafana and in the Record), a rules file is one group named by the file, a rule
titled with the unit's name fails, and any group `folder` fails (2.2.0 still replaced the flat
one). An application whose rules file is named after it, or whose rule titles start with its
name, renames them first.
Its ConfigMap keys each rules document `<unit>.<file>.yaml` (was `<file>.yaml`): the sidecar
writes every unit's into one directory, where two units' file names met.

### 2.3.1

2.3.1 adds the health relay to the catalog so a verdict listener can admit its pods alone.

### 2.4.0

2.4.0 widens the tier selectors for the label's new values: `to: [applications]` admits a
namespace whose tier is app or application, the prober's egress app, application, platform or
service. Every namespace still carries the old value; studio-actions and the cluster chart move
them once every application runs 2.4.0. An application on 2.3.0 selects the old values alone.
2.4.0 also links a unit's dashboards to the generic Workload dashboard by its new uid,
host-workload (was platform-workload): the host unit is `host` (src/kubernetes/host/), deployed
with this version, so an application on 2.3.0 links a uid that is gone until it redeploys.

### 2.6.0

2.6.0 introduced the model gateway contract alongside its predecessor.

2.6.0 grants studio-os the Records (files/generated/grants.yaml) and admits it on victoria-metrics'
query path (the catalog): os, the one app that replaces studio-console and studio-portal. An
application on 2.4.0 renders as before; studio-portal keeps its grant until its release is gone.

### 2.7.1

2.7.1: the MCP gateway's unit is agentgateway, named after its software as every Service is
(ADR-037); the catalog says so, and `to: [agentgateway]` replaces `to: [mcp-gateway]`. No
application names it: an application on 2.6.0 renders as before.

2.7.1 also updates the catalog. OpenPanel's workloads are openpanel-* (were op-*), so its
entries select app.kubernetes.io/name: openpanel-api and openpanel-dashboard. No application
consumes OpenPanel: an application on 2.6.0 renders as before and needs no redeploy.
2.7.1 also retires the portal access to Records and queries once studio-os serves both.

### 2.9.0

2.9.0 selects only service and application. Every namespace must already have its
new tier. Clients use cli-proxy-api, agentgateway and os before the transition grants go.
