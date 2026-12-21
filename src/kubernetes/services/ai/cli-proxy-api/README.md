# cli-proxy-api

The one door between the studio's applications and a language model. It offers an
OpenAI-compatible API and holds the estate's single Claude subscription login, so
no application needs a provider key.

Applications reach it inside the cluster. The founder also reaches it from the
tailnet, at `https://cli-proxy-api.internal.jterrazz.com`.

## Why it is here

The founder pays for one Claude subscription. Without a gateway, each application
would need its own key, its own bill and its own rotation.

With it, an application writes `consumes: [cli-proxy-api]` and receives
`OPENAI_BASE_URL` and `OPENAI_API_KEY`, the two variables its SDK already reads.
The key is a public placeholder; the real login stays here. The concept is
[Gateways](../../../../../docs/concepts/gateways.md#the-model-door).

It runs the image published by
[CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI), unmodified, so it is
a Service
([ADR-037](../../../../../docs/decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

## How it works

```mermaid
flowchart LR
  APP["signews-api"] -->|"OpenAI API, inside the cluster"| GW["cli-proxy-api"]
  FD["Founder, tailnet"] -->|"API and management panel"| GW
  GW -->|"access token"| CL["Claude"]
  GW <-->|"login, refreshed by itself"| VOL[("volume data")]
```

- **Models.** `GET /v1/models` lists every model of the provider, plus one alias
  per family, such as `opus-latest`. An alias moves only by a commit in
  `upstream/config.yaml`.
- **The login** is an OAuth token in the volume. It is created once by hand, then
  the proxy refreshes it. It survives every deploy.
- **The log.** A call between pods never crosses Traefik, so the proxy's own log
  is the only record of what callers received.

## Boundaries

- **No client key, on purpose** (`api-keys` is empty). Its boundary is the
  network: the applications named in its `to`, and the tailnet route. Adding a
  caller is one line in that `to`, plus the caller's own `consumes`.
- **The management API has a password**, `MANAGEMENT_PASSWORD`. Five failures
  from one address lock that address out for thirty minutes. Test it with
  `tests/management.sh`, which starts a disposable copy of the pinned image, not
  against the live service.
- **It may reach any internet address.** It needs the provider and the download
  of the management panel, and the network policy does not filter by domain.
- **The image is pinned by digest.** This pod holds the model login, so a tag
  published again must not reach it unreviewed.

## What was rejected

- **A provider key per application.** More secrets, more bills, and no single
  place to see or stop the usage.
- **Variables named after the tool.** Every client would have to translate them
  for its SDK
  ([ADR-050](../../../../../docs/decisions/050-gateway-variables-follow-the-client.md)).
- **A redirect from the old host.** Callers POST with a body and do not follow
  one ([Rename a host](../../../../../docs/guides/rename-a-host.md)).

## What can go wrong

- **The provider refuses to refresh the login.** It shows twice, about four hours
  apart. First the log carries refresh failures while callers still succeed.
  Then the current access token expires, and callers get 503 `auth_unavailable`.
- **An empty volume still looks ready.** Without a login, `/v1/models` answers
  200 with an empty list. No `claude-*` model in the list means no login.
- **`response_format` is dropped** on the way to Claude. The call succeeds and
  returns prose. Put the schema instruction in the last user message: system
  messages are ignored too. The `gateway` provider of `@jterrazz/intelligence`
  does it.
- **A rename cuts the callers.** On 2026-12-15 the proxy moved in one step and
  signews-api in a later one, which failed for about three hours (`ENOTFOUND`).
  Move both in the same window.
- **Streamed responses use memory.** The pod was killed at 256Mi. The limit is
  now 512Mi, with `GOMEMLIMIT` at about 90% of it.
- **Token files readable by everyone.** They were found in mode 0644 and set to
  0600 on 2026-12-15. A test of the node contract now checks their mode.

## Not in code

- `MANAGEMENT_PASSWORD`, in Infisical under `/services/ai/cli-proxy-api`.
- The management panel, downloaded into the volume at run time
  (`MANAGEMENT_STATIC_PATH`): the image's own folder is not writable by the user
  the chart runs it as.
- The image declares no user and sets its clock to Shanghai. Here it runs as uid
  1000, in UTC.

### Log in to Claude

A login is needed when the volume holds no working token: the volume is new, or
Claude no longer accepts the refresh token. Both ways below write the same token
to `/data`, and the running proxy picks it up without a restart.

**From the management panel**, in a browser on the tailnet:

1. Open `https://cli-proxy-api.internal.jterrazz.com/management.html` and sign in
   with `MANAGEMENT_PASSWORD`.
2. On the OAuth page, start the Claude login and approve it.
3. Claude redirects to `http://localhost:54545/callback?code=...&state=...`. The
   page fails to load, as expected: the listener is in the pod.
4. Copy that whole address into the panel's callback field. The proxy exchanges
   the code and writes the token.

**From two terminals**, when the panel is unreachable:

1. Forward the callback port:

   ```bash
   kubectl -n ai-cli-proxy-api port-forward deploy/cli-proxy-api 54545:54545
   ```

2. In the second terminal, start the login, then open the address it prints and
   approve:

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
