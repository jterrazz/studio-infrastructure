# ADR-018: Pod Security defaults to restricted

**Status:** Accepted
**Date:** 2026-10-24

## Context

Pod Security is Kubernetes' check on what a pod may ask of the machine: root,
privileges, host access. A label on each namespace sets its level. Platform
namespaces had theirs in `charts/cluster/values.yaml`. On 2026-10-24,
applications' CI created namespaces without one, and with no default for the
cluster, their pods escaped the check.

## Decision

Every namespace is held to `restricted`, the strictest level, unless it is one of
the few named exceptions.

- **The node applies the default**: it enforces, warns and audits at `restricted`
  for a namespace without its own labels. The template, `pod-security.yaml.j2`,
  exempts `kube-system`, because k3s needs host access there.
- **Service namespaces follow the tree.** Their default, in `policy/cluster.yaml`,
  is `restricted`. Two enforce `privileged`: `agents-node-exporter`, which needs
  the host's network, and `agents-node-logs`, which mounts host paths. The
  platform creates each application's namespace at `restricted` too (ADR-017).
- **Host access is granted to a workload, not to a namespace.** A `privileged`
  namespace would admit it for anything deployed there. The `host-access` policy
  (`src/kubernetes/charts/cluster/templates/admission/host-access.yaml`) narrows
  it for the whole cluster. A pod that asks for the host's network, PID or IPC
  namespace, a host path or a privileged container is admitted only in
  `kube-system`, or under the `node-exporter` and `node-logs` ServiceAccounts in
  their own namespaces.
- **An application cannot opt out.** The ownership policy refuses a `privileged`
  level on an application's namespace.
- **The manifest chart fails first.** When an application loosens its
  securityContext past what `baseline` admits, the render fails and its own CI log
  says why. Otherwise it would be an admission error inside a `helm --atomic`
  rollback.

**Rejected: a namespace that groups workloads by privilege.** It would split the
telemetry stack, and name a namespace after a property instead of its contents.

## Consequences

- A workload that needs host access must pass both the namespace's level and the
  workload policy. Adding a node agent means reviewing both.
- The upgrade test catches a refusal before production. The host access cases are
  in `specs/specs/admission/host-access/`.

## Revisions

Revised 2026-12-21, to match the code since 2026-12-17: the platform creates application namespaces.

Revised 2026-12-18 for the restricted default and two host agents.

Written 2026-10-24 from the comments in `src/kubernetes/cluster/namespaces.yaml`,
the app chart's hardening tests and the k3s Pod Security template (commit 4584007) that this record summarises; the template keeps its comments, since
it is rendered onto the node.
