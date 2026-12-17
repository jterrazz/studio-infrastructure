# cli-proxy-api

The model gateway, the `gateway-ai` contract: the one endpoint every application calls
for a language model, holding the estate's single Claude subscription login. It is for
whoever writes an application that needs a model, or is told "the pipeline gets 503".
Private at `https://gateway-ai.internal.jterrazz.com` for the founder, and inside the
cluster for the applications that consume it.

## Why it is here

One login, many callers. The founder pays one Claude subscription; without a gateway
each application would need its own provider key, its own billing and its own rotation.
With it an application writes `consumes: [gateway-ai]` and receives
`GATEWAY_AI_BASE_URL`, never a credential. It runs upstream's own image
([CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)), so it is a Service:
nothing of its code is the founder's
([ADR-037](../../../../../docs/decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).
The concept is [Gateways](../../../../../docs/concepts/gateways.md#the-model-gateway).

## How it works

```mermaid
flowchart LR
  APP["signews-api<br/>consumes: gateway-ai"] -->|"GATEWAY_AI_BASE_URL, in cluster"| GW["cli-proxy-api<br/>OpenAI-compatible /v1"]
  FD["Founder, tailnet"] -->|"gateway-ai.internal"| GW
  GW -->|"access token"| CL["Claude"]

  VOL[("volume data<br/>the login, auth-dir")] --- GW
  FD -->|"management panel, OAuth once"| VOL
  GW -->|"refreshes by itself"| VOL
```

- A caller sees an OpenAI chat-completions API. `GET /v1/models` lists every upstream id
  plus one `<family>-latest` alias per family (`upstream/config.yaml`,
  `oauth-model-alias`): a caller that names an alias follows the family, and the alias
  moves only by a commit there.
- The login is an OAuth token in the volume, made once through the management panel and
  refreshed by the proxy. It survives every deploy because the volume does.
- Calls between pods never cross Traefik, so its own log is the only record of what
  callers got.

## Boundaries

The management API separately requires `MANAGEMENT_PASSWORD`. Five failures
from one address lock it out for thirty minutes. Run `tests/management.sh`
against the pinned image with no network or data volume. Watch checks the
public edge and the model listing without attempting a management login.

- **No client key exists on purpose** (`api-keys` is empty). The applications its `to`
  names and the tailnet route are its whole boundary: adding a caller is a line in its
  `to`, reviewed here, plus the caller's own `consumes`.
- It uses `internet` for the provider and the management panel download.
  The policy does not restrict outbound traffic to named domains.
- Its check proves it lists models, not that the subscription answers: a completion
  would spend the subscription on every probe. The two log rules catch refresh errors and failed real calls.
- The image is pinned by digest: this pod holds the model login, so a re-pushed tag must
  not reach it unreviewed.

## What was rejected

- **A provider key per application**: more secrets, more bills, and no single place to
  see or cut usage.
- **The names `intelligence`, `models` and `OPENAI_BASE_URL`.** The unit was the
  founder's own `studio-intelligence` application until December 2026; the host was
  `intelligence.internal` and the variable `STUDIO_INTELLIGENCE_BASE_URL`. A host and a
  contract name what the client configures, never the software, so both became
  `gateway-ai`. `OPENAI_BASE_URL` was refused: the gateway carries a Claude login, the
  name puts a vendor back in every client, and any OpenAI SDK would read it unasked.
- **A redirect from the old host**: callers POST with a body and do not follow one. The
  old host and variable were served beside the new ones until nothing called them.

## What can go wrong

- **A consumer cut from its provider.** During the cutover of 2026-12-15, signews-api
  called the old in-cluster name for about three hours (`ENOTFOUND`) because the provider
  moved in one step and its consumer in a later one. A consumer and its provider switch
  in the same window.
- **`response_format` is dropped** on the way to Claude: the call succeeds and answers
  prose, with no error. A schema instruction in the last user message works (system
  messages are ignored too); `@jterrazz/intelligence`'s `gateway` provider does it.
- **A refused refresh shows twice, about four hours apart.** First the log carries
  refresh failures while callers still succeed on the access token already issued. When
  that token expires, callers get 503 `auth_unavailable`.
- **A fresh volume still turns ready**: `GET /v1/models` answers 200 with an empty list
  when no credential is loaded. A list with no `claude-*` id is this case.
- **Memory**: the pod was OOM-killed at 256Mi while buffering streamed responses; the
  limit is 512Mi with `GOMEMLIMIT` at about 90% of it.
- **File modes**: the token files were found world-readable (0644) and set to 0600 on
  2026-12-15; a spec of the host contract checks the modes on every deploy.

## Not in code

- The management panel's password is `MANAGEMENT_PASSWORD` in `/services/ai/cli-proxy-api`.
- The panel is downloaded at run time into the volume (`MANAGEMENT_STATIC_PATH`), since
  the image's own directory is not writable by the chart's user.
- Upstream's image declares no user and sets its time zone to Asia/Shanghai; it runs as
  uid 1000 in UTC.

### Log in to Claude

A login is needed when the volume holds no working token: a fresh
volume, or a refresh token Claude no longer accepts. Two ways land the same token in
`/data`; the running proxy picks the file up by itself, with no restart.

1. **The management panel**, from a browser on the tailnet: open
   `https://gateway-ai.internal.jterrazz.com/management.html`, sign in with
   `MANAGEMENT_PASSWORD`, start the Claude login on the OAuth page and approve it. Claude
   then redirects to `http://localhost:54545/callback?code=...&state=...`, which fails to
   load: that listener is in the pod. Paste the whole failed URL into the panel's
   callback field; the proxy exchanges the code and writes the token.
2. **kubectl**, when the panel is unreachable, from two terminals. The first forwards the
   callback port, the second runs the login against the deployed config; open the URL it
   prints and approve:

   ```bash
   kubectl -n ai-cli-proxy-api port-forward deploy/cli-proxy-api 54545:54545
   kubectl -n ai-cli-proxy-api exec -it deploy/cli-proxy-api -c cli-proxy-api -- \
     /CLIProxyAPI/CLIProxyAPI -config /CLIProxyAPI/config.yaml -claude-login -no-browser
   ```

## Alerts

Signews's news pipeline depends on this gateway, so its failure becomes a public symptom
within hours. Both rules read the proxy's own log over one hour, because the proxy
retries a refused refresh every thirty minutes.

### cli-proxy-api-refresh-failing

Why: a refused refresh gives about four hours of warning before callers fail, with a written gesture. More than one failure line in an hour means two attempts in a row, not a transient error.

Respond: read the last hour of log for `Refresh token expired` or `invalid_grant`. If
the refusal is confirmed, follow [Log in to Claude](#log-in-to-claude). Recovered when a
fresh call succeeds and the window clears.

### cli-proxy-api-callers-failing

Why: the symptom on the callers' side: more than five POST requests answered 5xx in an hour. In-cluster calls never cross Traefik, so this log is the only place it shows.

Respond: read the upstream's answer in the log. A 503 `auth_unavailable` is the expired
login; other 5xx can be an outage of the provider, where waiting is the gesture.

### models-listed

Why: proves the process answers and holds at least one model, the precondition of every call. It cannot prove the subscription answers: a completion per probe would spend it.

Respond: `GET /v1/models` from the tailnet. An empty list is a missing login; no answer
is the pod, its volume or its memory.

### web

Why: the derived check of its tailnet route: the management host answers through its Service. It shares its cause with `models-listed`.

Respond: as `models-listed`.
