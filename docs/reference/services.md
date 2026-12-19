# Services

What runs on the cluster that is not an application, by capability. For
someone who wants to know what the platform offers, what a pod belongs to, or
where a tool's context is written. Each unit's README says what it is, why it
is here, what was rejected and what can go wrong; its manifest says how it
runs.

Source: the `identity`, `runtime`, `storage` and `connections` of every
`manifest.yaml` under `src/kubernetes/services/`. The helmfile derives every release from the same folders,
so a folder cannot be deployed and missing here.

A capability is what the cluster offers, and it is one word everywhere: the
folder, the namespace and the Infisical folder of every service that provides
it ([Units](../concepts/units.md), [Names](names.md)). A service is named
after its software, since the capability already says its role.

Run `make -s generate VIEW=services` for workloads, storage and hosts by capability.

## The host level

[host](../../src/kubernetes/host/README.md) is the unit of what no single
service owns: the node, the cluster and the ingress. It runs nothing. It
carries their dashboards and alert rules, in the namespace `host`, the
Grafana folder `Host` and the Infisical folder `/host`.

## Not here

The applications of the estate are each in their own repository, and this
one holds no copy of their manifests. Studio OS lists them live from their
Records. The platform names an application only in its grants
([Policy](policy.md), [Boundary](../concepts/boundary.md)).

Tools that were removed or rejected are not coming back because a list
names them: Prometheus, Loki, Tempo and Alloy
([ADR-005](../decisions/005-telemetry-runs-on-the-victoriametrics-family.md)),
ToolHive
([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)),
n8n, Portainer and LibreChat.
