# Rotate a credential

How to replace a secret without an outage, and the two traps that make a
rotation look done when it is not. Where each secret lives and who reads it
is [the secrets reference](../reference/secrets.md).

> **For:** the founder, who owns every credential, and an operator helping without seeing a value.
> **Before:** [Secrets](../concepts/secrets.md).
> **Next:** [Operate](operate.md).

## When to use this

A credential leaked, expired, or reached its rotation date. An agent never
reads a secret's value: it compares hashes, checks key names and runs the
gestures; the founder creates and stores the value.

## How a secret travels

Knowing the path tells you which gesture a rotation needs.

```mermaid
flowchart LR
  I[("Infisical")]
  I -->|"operator, every 5 min"| S["Secret &lt;unit&gt;-secrets"]
  S -->|"env, read at start"| P["Pod"]
  I -->|"fetched once per deploy"| A["Ansible"]
  A --> B["Secrets no operator can provide<br/>(cloudflare-api-token, registry-auth)"]
```

- **A secret a unit reads** is synced by the Infisical operator from the
  unit's own folder. A pod reads it as environment at start, so a new value
  needs a rollout restart.
- **A secret the deploy reads** is fetched once by the play's first role
  ([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)),
  so a new value needs a platform deploy.

## 1. Rotate by kind

| What | How |
| --- | --- |
| Any Infisical-held secret of a unit | Change it in Infisical. The operator resyncs every 5 minutes (its default; no resource sets `syncConfig`). To force it: `kubectl delete pod -n services-secrets -l control-plane=controller-manager`. Then restart the workloads that read it. |
| `CLOUDFLARE_TUNNEL_TOKEN` | A new connector token in Zero Trust, stored in `/services/networking/cloudflared`, a resync, then `kubectl rollout restart deploy/cloudflared -n services-networking`. |
| `CLOUDFLARE_DNS01_TOKEN` | A new token (Zone, DNS, Edit on `jterrazz.com`) in `/host`, then `make deploy-platform`, which rewrites `cloudflare-api-token`; revoke the old one. |
| `CLOUDFLARE_RECORDS_TOKEN` | A new token (Zone, DNS, Edit on every public zone; Account, Cloudflare Tunnel, Edit) in `/services/networking/external-dns`, a resync, then `kubectl rollout restart deploy/external-dns -n services-networking`; revoke the old one. |
| The registry accounts | Two accounts overlapping, never a swap: [step 2](#2-rotate-the-registry-accounts). |
| The CI deploy SSH key | `ssh-keygen -t ed25519`, the public half into `security_ci_deploy_pubkey`, `gh secret set CI_DEPLOY_SSH_PRIVATE -R jterrazz/studio-infrastructure`, then `make deploy` (a host role, so never from CI). |
| The MCP client tokens | Mint a new ServiceAccount token with the audience `gateway-mcp`, as the agentgateway README describes; the old one dies at its expiry. |

Why two Cloudflare tokens: the DNS01 one is cert-manager's alone and edits
one zone; the records one belongs to external-dns and the deploy. A leak of
either is contained to its job.

## 2. Rotate the registry accounts

The push account authenticates CI's pushes and the chart publish; the
read-only account every kubelet pull. A single swap breaks whichever side
has not caught up, and one of those is the pipeline that would fix it. So
the accounts overlap: add the new one, move everything onto it, drop the old
one. The push account's name alternates between `deploy` and `deploy-next`,
the two names Zot grants write to; any other name only reads. Never print a
value: read it from Infisical and pass it through the environment.

1. **Add the new account to the server by hand.** List the live names:

   ```bash
   kubectl get secret registry-auth -n services-registry \
     -o jsonpath='{.data.htpasswd}' | base64 -d | cut -d: -f1
   ```

   Append the new name's line, the password on stdin, never as an argument:

   ```bash
   kubectl get secret registry-auth -n services-registry \
     -o jsonpath='{.data.htpasswd}' | base64 -d > /tmp/htpasswd
   printf '%s' "$NEW_REGISTRY_PASSWORD" | htpasswd -niB "$NEW_REGISTRY_USERNAME" >> /tmp/htpasswd
   kubectl create secret generic registry-auth -n services-registry \
     --from-file=htpasswd=/tmp/htpasswd --dry-run=client -o yaml | kubectl apply -f -
   rm -f /tmp/htpasswd
   kubectl rollout restart deploy/zot -n services-registry   # Zot reads it at start
   ```

2. **Store the new pair in the `studio-ci` project** (`REGISTRY_PUSH_*` or
   `REGISTRY_PULL_*`), generated without whitespace: a netrc line cannot
   carry one.

3. **Resync** with `kubectl delete pod -n services-secrets -l
   control-plane=controller-manager`; no application redeploy is needed.

4. **Verify every namespace is fresh**: identical versions mean one
   Infisical revision, and every resource must be `Ready`.

   ```bash
   kubectl get secret registry-credentials -A \
     -o custom-columns='NS:.metadata.namespace,VERSION:.metadata.annotations.secrets\.infisical\.com/version'
   kubectl get infisicalsecret -A
   ```

5. **Drop the old account**: a platform deploy regenerates `registry-auth`
   from Infisical alone. Restart the registry, then list the names again.

   ```bash
   gh workflow run main.yaml -R jterrazz/studio-infrastructure   # or make deploy-platform
   kubectl rollout restart deploy/zot -n services-registry
   ```

The pipeline logs in to the registry before anything else, so step 5 is safe
while both accounts are live, and only then.

## Prove it

- `kubectl get infisicalsecret -A`: every resource `Ready`.
- `make smoke` green, and the unit that reads the secret passes its checks.
- For the registry: an application's Deploy pushes and the node pulls
  (`kubectl get pod -A | grep ImagePull` is empty).
- The old credential is revoked at its issuer, not only removed here.

## If it goes wrong

### A deleted managed Secret does not come back

The operator caches the Infisical ETag per `InfisicalSecret` and writes
nothing while the value is unchanged (`Secrets unchanged (server ETag
match), skipping reconciliation`), and with `creationPolicy: Orphan` it
never checks that the Secret it created still exists. A Secret deleted by
hand stays gone while its resource reports `Ready`. Change the value in
Infisical, or recreate the resource:

```bash
kubectl get infisicalsecret <name> -n <ns> -o yaml > /tmp/cr.yaml   # keeps the Helm annotations
kubectl delete -f /tmp/cr.yaml && kubectl apply -f /tmp/cr.yaml && rm -f /tmp/cr.yaml
```

### Other traps

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The pod still uses the old value | env is read at start | `kubectl rollout restart` the workload |
| A deploy secret did not change | Ansible fetched it before the change | run the platform deploy again |
| `infisical-secret-not-synced` fires | a folder or key is missing in that environment | create it in Infisical; the key names are in the unit's manifest |
| CI cannot log in to the registry mid-rotation | the old account was dropped before `studio-ci` held the new pair | add the account again by hand (step 1) |
