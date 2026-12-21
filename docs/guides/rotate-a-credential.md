# Rotate a credential

How to replace a secret without an outage, and the two traps that make a
rotation look done when it is not. Where each secret lives and who reads it
is [the secrets reference](../reference/secrets.md).

> Before: [Secrets](../concepts/secrets.md). Next: [Operate](operate.md).

## When to use this

A credential leaked, expired, or reached its rotation date. An agent never
reads a secret's value: it compares hashes, checks key names and runs the
gestures; the founder creates and stores the value.

## Which gesture it needs

A pod reads a secret when it starts, so a new value needs a **restart**. The
deploy reads its own once per run, so a new value needs a **platform deploy**
([the three ways](../concepts/secrets.md#three-ways-a-secret-travels)).

## 1. Rotate by kind

| What | How |
| --- | --- |
| Any Infisical-held secret of a unit | Change it in Infisical. The chart sets `syncConfig.resyncInterval: 5m`. Verify reconciliation before restarting anything. Then restart the workloads that read it. |
| `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` | Run the platform deploy and check the tunnel configuration read and catch-all reconciliation. |
| `CLOUDFLARE_TUNNEL_TOKEN` | A new connector token in Zero Trust, stored in `/services/networking/cloudflared`, a resync, then `kubectl rollout restart deploy/cloudflared -n networking-cloudflared`. |
| `CLOUDFLARE_DNS01_TOKEN` | Run `make deploy LAYER=platform` to rewrite `cloudflare-api-token`, restart cert-manager and confirm a fresh DNS-01 issuance reaches Ready. |
| `CLOUDFLARE_SECURITY_TOKEN` | Replace the account token in `/host`, [check the edge](check-the-edge.md) after the platform deploy and revoke the previous token. |
| `CLOUDFLARE_RECORDS_TOKEN` | Resync the Secret, run `kubectl rollout restart deploy/external-dns -n networking-external-dns` and check a full sync for errors. Verify the next platform deploy reconciles the wildcards and alias. |
| The registry accounts | Two accounts overlapping, never a swap: [step 2](#2-rotate-the-registry-accounts). |
| The CI deploy SSH key | `ssh-keygen -t ed25519`, the public half into `node_access_ci_deploy_pubkey`, `gh secret set CI_DEPLOY_SSH_PRIVATE -R jterrazz/studio-infrastructure`, then `make deploy` (a host role, so never from CI). |
| The MCP client tokens | Mint a new ServiceAccount token with the audience in `upstream/policy.yaml`, as the agentgateway README describes; the old one remains valid until expiry. For a leak, change the allowed client identity as well. |

### Cloudflare account tokens

The five tokens, their rights and their folders are listed in [Outside the
repository](../reference/outside.md#cloudflare). The two DNS tokens rotate
independently. Before revoking a previous token, check that the replacement
returns `active` from `GET /accounts/{id}/tokens/verify` and prove its consumer
works.

### Tunnel administration

Keep the connector token in cloudflared's folder. The controller reads
`CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_TUNNEL_ID` and
`CLOUDFLARE_TUNNEL_ADMIN_TOKEN` from `/services/networking/cloudflared`. It
writes the alias with `studio-dns` and reconciles the catch-all with
`studio-tunnel`. Check public and private routes after rotating either token.

### Credentials kept in a console

The founder manages each credential. Check replacement scopes in
[Outside the repository](../reference/outside.md).

| What | Where it is made | Then |
| --- | --- | --- |
| A Cloudflare account token | the account's settings, access management, Account API Tokens; never under the profile | store it under the same key, prove its reader, revoke the previous one |
| A Tailscale trust credential | the admin console, trust credentials; one per OIDC subject | change its tag only after the policy's tests pass; no value is stored anywhere |
| The node's Tailscale OAuth client | the admin console | store the pair in `/host`, then `make deploy`: the join is a host role |
| `studio-host` | Infisical, the identity's client secrets | replace it in the Mac's `.env`, in this repository's Actions secrets, then deploy so the operator's Secret follows |
| OpenKnowledge's `GH_TOKEN` | GitHub, fine-grained tokens: contents read and write on `jterrazz/studio-knowledge` alone | store it, check the pod restarted on the new value, then its `github-sync` check |
| The Slack bot token or webhook | the **Studio** app | [Connect alert monitors](connect-alert-monitors.md) |

## 2. Rotate the registry accounts

The push account authenticates CI's pushes and the chart publish; the
read-only account every kubelet pull. A single swap breaks whichever side
has not caught up, and one of those is the pipeline that would fix it. So
the accounts overlap: add the new one, move everything onto it, drop the old
one. The push account's name alternates between `deploy` and `deploy-next`,
the two names Zot grants write to; any other name only reads. Never print a
value: read it from Infisical and pass it through the environment.

1. **Add the new account on the server.** During a maintenance window,
   have the operator append a bcrypt entry to `registry-auth` in
   `registry-zot`, keeping the existing accounts. Supply the password
   on standard input to `htpasswd`. Keep hashes out of terminal output,
   shared temporary files, logs and shell history. Restart Zot and confirm
   both accounts work before changing any clients. Pause competing deploys
   during the overlap because bootstrap rewrites this Secret.

2. **Store the new pair in the `studio-ci` project** (`REGISTRY_PUSH_*` or
   `REGISTRY_PULL_*`), generated without whitespace: a netrc line cannot
   carry one.

3. **Wait for the operator's next sync** on the five-minute interval.
   A pull credential refresh needs no application redeploy.

4. **Verify every namespace is fresh**: identical versions mean one
   Infisical revision, and every resource must be `Ready`.

   ```bash
   kubectl get secrets -A --field-selector metadata.name=registry-credentials \
     -o custom-columns='NS:.metadata.namespace,VERSION:.metadata.annotations.secrets\.infisical\.com/version'
   kubectl get infisicalsecret -A
   ```

5. **Drop the old account**: a platform deploy regenerates `registry-auth`
   from Infisical alone. Restart the registry, then list the names again.

   ```bash
   gh workflow run main.yaml -R jterrazz/studio-infrastructure   # or make deploy LAYER=platform
   kubectl rollout restart deploy/zot -n registry-zot
   ```

The pipeline logs in to the registry before anything else, so step 5 is safe
while both accounts are live, and only then.

## Prove it

- `kubectl get infisicalsecret -A`: every resource `Ready`.
- `make test VANTAGE=auto` green, and the unit that reads the secret passes its
  checks.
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
