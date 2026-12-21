# ADR-018: Pod Security defaults to restricted

**Status:** Accepted
**Date:** 2026-10-24

## Context

Platform namespaces labelled themselves with Pod Security levels in
`charts/cluster/values.yaml`. On 2026-10-24, application CI created unlabelled
namespaces. Without a cluster default their pods escaped admission checks.

## Decision

- **The node enforces, warns and audits at `restricted`** for namespaces
  without their own labels. The `pod-security.yaml.j2` template exempts
  `kube-system` because k3s needs host access there.
- **Service namespaces follow the tree**. The default in `policy/cluster.yaml`
  is `restricted`. Only `agents-node-exporter` and `agents-node-logs` enforce
  `privileged`. The exporter needs host networking and the reader mounts
  host paths. Each application deploy owns its namespace (ADR-017).
- **Host access is granted per workload, not per namespace.** A
  `privileged` namespace admits host access for anything deployed there, so
  the `host-access` ValidatingAdmissionPolicy (`src/kubernetes/charts/cluster/templates/admission/host-access.yaml`)
  narrows it for the whole cluster: a pod asking for the host network, PID or
  IPC namespace, a hostPath volume or a privileged container is admitted only
  in `kube-system` or under the `node-exporter` and `node-logs`
  ServiceAccounts in their respective agent namespaces. A namespace grouped by privilege
  instead of by domain was rejected: it would split the telemetry stack and
  name a namespace after a property instead of its contents.
- **An app cannot opt out**: the ownership policy refuses a `privileged`
  level on a namespace an app creates.
- **The manifest chart fails at render** when an app loosens its securityContext
  past what baseline admits, so the app's own CI log says why, instead of an
  admission error inside a `helm --atomic` rollback.

## Consequences

- A workload that needs host access must pass both namespace admission
  and the workload policy. Adding an agent requires reviewing both.
- The upgrade test catches admission failures before a production rollout.
  The host access cases live in `specs/specs/admission/host-access/`.

## Revisions

Revised 2026-12-18 for the restricted default and two host agents.

Written 2026-10-24 from the comments in `src/kubernetes/cluster/namespaces.yaml`,
the app chart's hardening tests and the k3s Pod Security template (commit 4584007) that this record summarises; the template keeps its comments, since
it is rendered onto the node.
