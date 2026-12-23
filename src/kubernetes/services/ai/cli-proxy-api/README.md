# cli-proxy-api

The one door between the studio's applications and a language model. It holds the login to the model provider, so no
application needs a key of its own.

It runs [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI), unmodified. Applications reach it inside the
cluster, and the founder on the private network at `https://cli-proxy-api.internal.jterrazz.com`.

## Why it is here

Without it, each application would hold a provider key, with its own bill and its own rotation, and no single place
would show or stop the usage.

With it, an application writes `consumes: [cli-proxy-api]` in its manifest. It receives `OPENAI_BASE_URL` and
`OPENAI_API_KEY`, the two variables its library already reads, and calls Claude through an OpenAI-compatible API. The
key is a public placeholder. Today one application uses it: `signews-api`.

The variables carry the client's names and not the tool's, so nobody has to translate them. That choice is still a
[proposal](../../../../../docs/decisions/050-gateway-variables-follow-the-client.md), though it is what runs.

## How it works

```text
 signews-api      Founder
      │              │
  ┌───┴──────────────┴───┐
  │    cli-proxy-api     │
  │  login, on its disk  │
  └──────────┬───────────┘
             │ renewed by itself
          Claude
```

- **Models.** `GET /v1/models` lists every model, plus one alias per family, such as `opus-latest`. An alias moves only
  by a commit in `upstream/config.yaml`.
- **The login** is created once by hand, then the proxy renews it. It survives every deploy.
- **The log** is the only record of what callers received, because calls inside the cluster never cross Traefik.

## Its limits

- **The network decides who may call**, not a key. To add a caller is one line in this unit's `to`, plus the caller's
  own `consumes`.
- **The management panel has a password**, and repeated failures lock the address out for a while. Test it with
  `tests/management.sh`, which starts a disposable copy, never against the live service.
- **It may reach any internet address.** It needs the provider and the download of its panel, and network rules do not
  filter by domain.
- **The image is pinned by digest.** This pod holds the login, so a tag published again must not reach it unreviewed.

## What can go wrong

- **The provider refuses to renew the login.** It shows twice, about four hours apart. First the log carries refusals
  while callers still succeed. Then the current token expires, and callers get 503 `auth_unavailable`.
- **An empty disk still looks ready.** Without a login, `/v1/models` answers 200 with an empty list. No `claude-*`
  model means no login.
- **`response_format` is dropped** on the way to Claude: the call succeeds and returns prose. System messages are
  ignored too. Put the schema instruction in the last user message, as the `gateway` provider of
  `@jterrazz/intelligence` does.
- **A rename cuts the callers.** On 15 December 2026 the proxy moved first and `signews-api` later, which failed for
  about three hours. Move both in the same window. A redirect does not help: callers POST and do not follow one
  ([Rename a host](../../../../../docs/guides/rename-a-host.md)).
- **Streamed answers use memory.** The pod was killed at 256Mi. The limit is now 512Mi, with `GOMEMLIMIT` at about 90%
  of it.

## Not in code

`MANAGEMENT_PASSWORD` is in Infisical, under `/services/ai/cli-proxy-api`. The panel is downloaded to the volume at run
time.

### Log in to Claude

You need this when the disk is new, or when Claude no longer accepts the login. Both ways write the same token to
`/data`, and the running proxy picks it up without a restart.

**From the management panel**, in a browser on the private network:

1. Open `https://cli-proxy-api.internal.jterrazz.com/management.html` and sign in with `MANAGEMENT_PASSWORD`.
2. On the OAuth page, start the Claude login and approve it.
3. Claude redirects to `http://localhost:54545/callback?code=...&state=...`. The page fails to load, as expected: the
   listener is in the pod.
4. Copy that whole address into the panel's callback field. The proxy exchanges the code and writes the token.

**From two terminals**, when the panel cannot be reached:

1. Forward the callback port:

   ```bash
   kubectl -n ai-cli-proxy-api port-forward deploy/cli-proxy-api 54545:54545
   ```

2. In the second terminal, start the login, then open the address it prints and approve:

   ```bash
   kubectl -n ai-cli-proxy-api exec -it deploy/cli-proxy-api -c cli-proxy-api -- \
     /CLIProxyAPI/CLIProxyAPI -config /CLIProxyAPI/config.yaml -claude-login -no-browser
   ```

## Alerts

Signews produces its news through this gateway, so a failure here becomes visible
to its readers within hours. The two rules read one hour of the proxy's log. The
checks prove only that it lists models: a real completion at each probe would
spend the subscription.

### cli-proxy-api-refresh-failing

Why: every application loses its model in about four hours, when the current access token expires. Claude refused to refresh the login at least twice in an hour, so this is not a passing error.

Respond: look for `Refresh token expired` or `invalid_grant` in the last hour of
log. If the refusal is confirmed, [log in to Claude](#log-in-to-claude). Recovered
when a new call succeeds and the log shows no refusal for an hour.

### cli-proxy-api-callers-failing

Why: applications are being refused a model now: more than five calls failed with a 5xx in an hour. Calls inside the cluster never cross Traefik, so only this log shows it.

Respond: read the error in the log. A 503 `auth_unavailable` is an expired login:
[log in to Claude](#log-in-to-claude). Another 5xx can be an outage of the
provider: wait for it to end. Recovered when calls succeed again.

### models-listed

Why: no application can call a model if the proxy is down or lists none. This check cannot tell whether the subscription answers, since a completion per probe would spend it.

Respond: call `GET /v1/models` from the tailnet. An empty list means a missing
login. No answer points to the pod, its volume or its memory. Recovered when the
list holds `claude-*` models.

### web

Why: the founder can no longer reach the management panel, which is the first way to repair the login. It usually fails for the same reason as `models-listed`.

Respond: as for `models-listed`. Recovered when the management page opens from
the tailnet.
