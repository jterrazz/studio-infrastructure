# k3s controls

The CIS benchmark is a public checklist for a safe Kubernetes. Here is how this node answers each
of its controls, and where it does something else on purpose.

Read it when you review the node's security, or before you upgrade k3s. It gives no score.

- **The numbers** are those of the [k3s CIS 2.0 assessment](https://docs.k3s.io/security/self-assessment-2.0),
  for k3s 1.34 to 1.37, and its [hardening guide](https://docs.k3s.io/security/hardening-guide).
- **N/A** means that what the control protects does not exist here.
- **"Check"** means a test reads it on the live node.

`make test VANTAGE=node`, on the cluster's Mac, runs the [node checks](.). A failure prints the
name of the control and nothing else, so no setting leaves the node. The
[admission probes](admission.py) offer Kubernetes a valid object, then the same one with a single
fault, and store neither. The wider [policy suite](../../policy/) runs from the tailnet, and
[Test](../../../../docs/guides/test.md) describes the throwaway cluster.

## Server and datastore

| Controls                                                 | How this node answers                                                                                                                                                                                                                                                                                             |
| -------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1.1.1 to 1.1.6                                           | Static pod files are N/A. The server embeds all three components. Check the root-owned systemd unit for writes and the server configuration for private modes.                                                                                                                                                    |
| 1.1.7, 1.1.8, 1.1.11, 1.1.12, 1.2.23, 1.2.26, 2.1 to 2.7 | N/A. [SQLite](../../../../docs/decisions/007-k3s-runs-single-node-on-sqlite.md) has no etcd process, peer, TLS listener or data owner. Check the database inside its root-only directory and both server tokens. [Recovery](../../../../docs/guides/back-up-and-restore.md) uses volume exports and redeployment. |
| 1.1.9, 1.1.10                                            | Check CNI address allocations for root ownership and private modes. The lock file carries no address.                                                                                                                                                                                                             |
| 1.1.13 to 1.1.18                                         | Check private admin, scheduler and controller kubeconfigs, including the operator copy on the node.                                                                                                                                                                                                               |
| 1.1.19 to 1.1.21                                         | Check the TLS directory, certificates and private keys for ownership and mode.                                                                                                                                                                                                                                    |
| 1.2.1 to 1.2.3                                           | Anonymous discovery must return 401 over trusted TLS. Static token files are refused. A Service with an external IP must be refused even to the administrator.                                                                                                                                                    |
| 1.2.4 to 1.2.8                                           | Check the running API's kubelet credentials, CA and Node plus RBAC authorization.                                                                                                                                                                                                                                 |
| 1.2.9, 1.2.10, 1.2.12 to 1.2.14                          | Require EventRateLimit and NodeRestriction, retain ServiceAccount and NamespaceLifecycle, reject AlwaysAdmit or disabled defaults.                                                                                                                                                                                |
| 1.2.11                                                   | Not applied, on purpose. The registry runs on this node, so after an outage the cached images must start before it does. Admission requires each application to use its own image, by digest.                                                                                                                     |
| 1.2.15 to 1.2.20                                         | Check loopback profiling settings, audit policy and nonempty log, rotation and the one-minute request timeout including its default.                                                                                                                                                                              |
| 1.2.21, 1.2.22, 1.2.30                                   | Require account lookup, signing and verification keys and no token expiry extension.                                                                                                                                                                                                                              |
| 1.2.24, 1.2.25, 1.2.29                                   | Check the serving key pair, client CA and negotiated cipher allow-list configuration.                                                                                                                                                                                                                             |
| 1.2.27, 1.2.28                                           | Check provider file permissions and path. The encryption spec checks active encryption and matching key hashes.                                                                                                                                                                                                   |
| 1.3.1 to 1.3.7, 1.4.1, 1.4.2                             | Check controller garbage collection, component credentials, signing key, root CA, rotation gate, loopback listeners and profiling flags.                                                                                                                                                                          |

## Identity and node

The k3s assessment skips section 3, authentication and audit, so this repository covers them
itself. The throwaway cluster tests who may deploy, with a temporary issuer in GitHub's place. The
[audit policy](../../../../src/ansible/roles/node_k3s/templates/audit-policy.yaml.j2) records who
read a Secret and what admission decided, never the content. The Mac and VictoriaLogs keep a copy,
and would be lost with the same machine.

| Controls             | How this node answers                                                                                                                                                                                                                                 |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 4.1.1, 4.1.2         | Separate kubelet unit N/A. The k3s unit starts the embedded agent.                                                                                                                                                                                    |
| 4.1.3 to 4.1.10      | Check proxy and kubelet credentials, agent CA and all kubelet configuration fragments for private modes and root ownership.                                                                                                                           |
| 4.2.1 to 4.2.6       | Check anonymous access off, webhook authentication and authorization, client CA, closed read-only port, bounded idle time and iptables chains.                                                                                                        |
| 4.2.7                | A ban on hostname override is N/A. k3s supplies the registered node name itself. The node check addresses that name through the authenticated proxy.                                                                                                  |
| 4.2.8, 4.2.9, 4.2.12 | Check positive event throughput, serving certificate, key and strong kubelet ciphers.                                                                                                                                                                 |
| 4.2.10, 4.2.11       | k3s manages renewal at startup. Check for explicit rotation opt-outs including the controller gate. This does not measure remaining certificate lifetime.                                                                                             |
| 4.2.13, 4.2.14       | The [kubelet fragment](../../../../src/ansible/roles/node_k3s/files/10-studio.conf) bounds processes per pod and enables RuntimeDefault. Both k3d and the live node read back the effective values. The host also checks kernel defaults and sysctls. |
| 4.3.1                | Check the proxy metrics listener on IPv4 loopback only.                                                                                                                                                                                               |

## Workloads

| Controls                       | How this node answers                                                                                                                                                                                                                          |
| ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 5.1.1, 5.1.7                   | Check cluster-admin bindings. Only the built-in administrator group and the k3s Helm installers qualify. Keep the local admin kubeconfig private.                                                                                              |
| 5.1.2 to 5.1.4                 | Review explicit verbs in the [platform roles](../../../../src/kubernetes/charts/cluster/templates/rbac/). Access reviews check Secret readers, direct pod creation and exec. Controllers that reconcile Secrets retain their named exceptions. |
| 5.1.5, 5.1.6                   | Default accounts have no rights. Check running workloads for automatic and projected default account tokens. API consumers use named accounts.                                                                                                 |
| 5.1.8 to 5.1.13                | Access reviews cover bind, escalation, impersonation, node proxy, certificate approval, webhooks and token creation. The volume dry run checks the path and owner constraint on the shared PV grant.                                           |
| 5.2.1 to 5.2.9, 5.2.11, 5.2.12 | Restricted Pod Security covers privilege, host namespaces and ports, escalation, root, capabilities and host paths. k3s needs ServiceLB. The two node agents have their own host-access policy, and tests cover both exceptions.               |
| 5.2.10                         | Windows HostProcess is N/A on the only node, Linux arm64.                                                                                                                                                                                      |
| 5.3.1, 5.3.2                   | Check default deny in every namespace, ingress only for kube-system where controllers need outbound access. k3d tests actual packets before and after restart.                                                                                 |
| 5.4.1, 5.4.2                   | Infisical supplies workload credentials. The manifest supports mounted files where the consumer accepts them. The others read them from the environment. Admission limits source folders and destinations.                                     |
| 5.5.1                          | An external image webhook is N/A: the registry itself starts here. The deployment workflow verifies signature and provenance. Kubernetes checks repository and digest for application images.                                                  |
| 5.6.1 to 5.6.4                 | Namespace ownership checks, restricted security contexts and the default syscall filter separate workloads. The node rejects any pod found in the default namespace during verification.                                                       |
