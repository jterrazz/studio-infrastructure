# Rotate a credential

Replace a secret without an outage. If it leaked, go straight to
[If it leaked](#if-it-leaked).

Only the maintainer creates and stores the values. An agent can do the rest without ever seeing one.

## The order that never fails

1. **Create** the new value at its issuer. Keep the old one valid.
2. **Store** it in Infisical, under the same key.
3. **Make its reader take it.** This step differs, and the table below says how.
4. **Prove** the reader works with it.
5. **Revoke** the old value at its issuer. Until then, nothing is rotated.

### If it leaked

1. **Revoke it at its issuer, now.** The service stops, and that is accepted.
2. **Create and store** the new value, then make its reader take it.
3. **End what the old one opened**: a token already issued can outlive the revocation. For an MCP client,
   change its identity too. For CI's SSH key or a registry account, remove the old one by hand.
4. **Look at what it was used for**, in the issuer's log, since the leak.
5. **Remove it from where it leaked.** Git history and logs keep it: consider it public.

## 1. Rotate by kind

A pod reads a secret when it starts. Infisical syncs every five minutes, then restarts by itself
the workloads our chart runs. **Check that the pod is newer than the change**, and restart it if
it is not. A tool installed from its own chart, such as external-dns, always needs you to restart
it. The deploy reads its own secrets at each run, so it needs a **platform deploy**.

| Credential | Make its reader take it | Proof |
| --- | --- | --- |
| A unit's secret | nothing for a workload of our chart, or a restart | a pod newer than the change, then the unit's checks |
| `CLOUDFLARE_TUNNEL_TOKEN` | the same, for `cloudflared` in `networking-cloudflared` | public sites answer |
| `CLOUDFLARE_RECORDS_TOKEN` | restart `external-dns` in `networking-external-dns`, then deploy the platform | a full sync without error |
| `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` | deploy the platform | the tunnel task succeeds |
| `CLOUDFLARE_SECURITY_TOKEN` | deploy the platform | [the edge](../../src/kubernetes/policy/README.md#the-edge) |
| `CLOUDFLARE_DNS01_TOKEN` | deploy the platform, then restart cert-manager | a new certificate reaches Ready |
| Registry accounts | [two accounts overlap](#2-rotate-the-registry-accounts) | a push and a pull |
| CI's SSH key | [the old key must be removed by hand](#3-rotate-cis-ssh-key) | the Deploy job connects |
| An MCP client's token | [mint a new one](../../src/kubernetes/services/ai/agentgateway/README.md). The old one stays valid until it expires, so after a leak change the client's identity too | the client lists its tools |

Before you revoke a Cloudflare token, `GET /accounts/{id}/tokens/verify` must answer
`active` for the new one.

### Credentials kept in a console

| Credential | Where to create it | Then |
| --- | --- | --- |
| A Cloudflare account token | the account's settings, Account API Tokens. Never your profile | store it, then the table above |
| A Tailscale trust credential | the admin console, one per GitHub subject | nothing to store. Change its tag only after the policy's tests pass |
| The node's Tailscale client | the admin console | store the pair in `/host`, then a full `make deploy`. A machine already connected uses it at its next sign-in |
| `studio-host` | Infisical, the identity's client secrets | replace it in the Mac's `.env` and in this repository's Actions secrets, then deploy |
| OpenKnowledge's `GH_TOKEN` | GitHub, fine-grained, contents of `jterrazz/studio-knowledge` only | store it, restart, and look at its `github-sync` check |
| The gateway's `GITHUB_READ_TOKEN` | GitHub, fine-grained, owner `jterrazz`, the repositories Studio OS lists; read on Actions, Contents, Dependabot alerts, Deployments and Pull requests | store it, then activate or prove the [GitHub route](../../src/kubernetes/services/ai/agentgateway/README.md#the-github-route) |
| The gateway's `GITGUARDIAN_TOKEN` | [GitGuardian](https://dashboard.gitguardian.com/api/personal-access-tokens), a personal access token with `scan`, `incidents:read` and `incidents:write` only | store it, then activate or prove the [GitGuardian route](../../src/kubernetes/services/ai/agentgateway/README.md#the-gitguardian-route) |
| Slack's bot token or webhook | the **Studio** app | store it, then restart `studio-alerts` for the token ([Slack](../reference/outside.md#slack)) |

## 2. Rotate the registry accounts

CI pushes with one account and the node pulls with another. Replacing one in a single
step can block the very pipeline that would repair it. So the new account is added,
everything moves to it, and the old one goes.

The push account's name alternates between `deploy` and `deploy-next`. The registry lets
only those two write.

1. **Pause deploys.** Each platform deploy rewrites the accounts from Infisical.
2. **Add the new account to the registry.** Append its bcrypt line to the Secret
   `registry-auth` in `registry-zot`, and keep the old ones. Give the password to
   `htpasswd` on standard input, and print no hash. Restart `zot`, then check that both
   accounts work.
3. **Store the new pair** in Infisical's `studio-ci` project: `REGISTRY_PUSH_*` or
   `REGISTRY_PULL_*`. The value must contain no whitespace.
4. **Wait for every namespace to have it.** All versions must be equal, and every
   resource `Ready`:

   ```bash
   kubectl get secrets -A --field-selector metadata.name=registry-credentials \
     -o custom-columns='NS:.metadata.namespace,VERSION:.metadata.annotations.secrets\.infisical\.com/version'
   kubectl get infisicalsecret -A
   ```

5. **Drop the old account.** A platform deploy rebuilds the list from Infisical alone:

   ```bash
   gh workflow run main.yaml -R jterrazz/studio-infrastructure
   ```

   That command returns at once. **Wait until the Deploy job has passed**, then restart the
   registry:

   ```bash
   kubectl rollout restart deploy/zot -n registry-zot
   ```

6. **Check that the old account is refused**, then let deploys resume.

## 3. Rotate CI's SSH key

A deploy adds a key to the node and never removes one. The old key therefore works until you
delete it.

1. Create a pair with `ssh-keygen -t ed25519`. Put the public half in
   `node_access_ci_deploy_pubkey`, then run `make deploy` from the Mac.
2. Put the private half in the GitHub secret `CI_DEPLOY_SSH_PRIVATE`.
3. Run a Deploy, and check that it connects.
4. Remove the old line from root's `authorized_keys`, on the node.

## Prove it

- `kubectl get infisicalsecret -A` shows every resource `Ready`.
- The checks of the unit that reads it are green, and `make test VANTAGE=auto` passes.
- For the registry, an application's Deploy pushes, and
  `kubectl get pod -A | grep ImagePull` finds nothing.
- The old value is refused by its issuer.

## If it goes wrong

| Symptom | Cause | What to do |
| --- | --- | --- |
| The pod still uses the old value | it started before the change arrived | restart it |
| The deploy still uses the old value | it read it before the change | deploy again |
| `infisical-secret-not-synced` fires | a folder or key is missing in that environment | create it. The manifest lists the names |
| CI cannot log in to the registry | the old account went too early | add it again by hand, step 2 |

### A deleted managed Secret does not come back

If someone deletes a synced Secret by hand, it stays gone while its `InfisicalSecret`
still says `Ready`. The operator writes only when the value changes in Infisical, and
does not check that its Secret exists. Change the value, or recreate the resource:

```bash
kubectl get infisicalsecret <name> -n <ns> -o yaml > "$TMPDIR/cr.yaml"
kubectl delete -f "$TMPDIR/cr.yaml" && kubectl apply -f "$TMPDIR/cr.yaml"
rm -f "$TMPDIR/cr.yaml"
```

## Next

- [Security](../concepts/security.md): how a secret reaches a program, and who can read it.
- [What lives outside this repository](../reference/outside.md): the consoles where some credentials are made.
