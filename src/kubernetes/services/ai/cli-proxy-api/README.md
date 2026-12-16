# cli-proxy-api

The `gateway-ai` capability, the AI gateway: the model gateway every application calls,
holding the estate's one Claude subscription login. Private at
`https://gateway-ai.internal.jterrazz.com` for the founder, and in the cluster for the
applications that consume it. The host and the capability name the contract a client
configures, never the software: another gateway would keep both.

`intelligence.internal.jterrazz.com`, the capability `intelligence` and
`STUDIO_INTELLIGENCE_BASE_URL` are the former names, still served for one release beside
the new ones (no redirect: a client POSTs). They go once the route counts no request for
7 days and no application consumes `intelligence` ([TODO](../../../../../TODO.md),
Retired names).

## Why it is here

One login, many callers: applications write `consumes: [gateway-ai]` and get
`GATEWAY_AI_BASE_URL`, never a provider key. It runs upstream's own image,
so it is a Service: nothing of its code is the founder's
([ADR-037](../../../../../docs/decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

## Boundaries

- **No client key exists on purpose**: the applications its `to` names and the tailnet
  route are its whole boundary. Adding a caller is a line in its `to`.
- It reaches the model providers and nothing else.
- Its check proves it lists models, not that the subscription answers: a completion
  would spend it on every probe. The two log rules of `telemetry/alerts` are the proof.

## What a caller sees

An OpenAI chat-completions API. `GET /v1/models` lists every upstream id plus one
`<family>-latest` alias per family (`upstream/config.yaml`, `oauth-model-alias`): a caller
that names an alias follows the family, and the alias moves only by a commit there.

- **`response_format` is dropped** on the way to Claude: the call succeeds and answers
  prose, with no error. A schema instruction in the **last user message** works (system
  messages are ignored too); `@jterrazz/intelligence`'s `gateway` provider does it.

## Not in code

- The login lives in its volume (`auth-dir`), made through the management panel, whose
  password `MANAGEMENT_PASSWORD` is in `/services/ai/cli-proxy-api`.
- The data directory keeps the old name, `/var/lib/k8s-data/studio-intelligence`.
- Upstream's image declares no user; it runs as the chart's uid 1000.

## Log in to Claude

The two rules of `telemetry/alerts` link here. A login is needed when the volume holds
no working token: a fresh volume, or a refresh token Claude no longer accepts.

- **A fresh volume** still turns ready: `GET /v1/models` answers 200 with an empty list
  when no credential is loaded. A model list with no `claude-*` id is this case.
- **A refused refresh** shows twice, about four hours apart. First the log carries
  `Token refresh attempt 1 failed` with `Refresh token expired` or `invalid_grant`
  (retried after 1, 2, 4, 8 and 16 minutes, then every 30), while callers still succeed
  on the access token already issued: `cli-proxy-api upstream credential refresh failing`
  fires after two matching lines in an hour. When that token expires, callers get 503
  `auth_unavailable`: the POST rule counts every 5xx and warns past five in an hour.

Two ways land the same token in `/data`; the running proxy picks the file up by itself,
with no restart, and it survives every deploy because the volume does.

1. **The management panel**, from a browser on the tailnet: open
   `https://gateway-ai.internal.jterrazz.com/management.html`, sign in with
   `MANAGEMENT_PASSWORD`, start the Claude login on the OAuth page and approve it. Claude
   then redirects to `http://localhost:54545/callback?code=...&state=...`, which fails to
   load: that listener is in the pod. Paste the whole failed URL into the panel's
   callback field; the proxy exchanges the code and writes the token.
2. **kubectl**, when the panel is unreachable, from two terminals. The first forwards the
   callback port, the second runs the login against the deployed config, so the token
   lands in its `auth-dir`; open the URL it prints and approve:

   ```bash
   kubectl -n platform-ai port-forward deploy/cli-proxy-api 54545:54545
   kubectl -n platform-ai exec -it deploy/cli-proxy-api -c cli-proxy-api -- \
     /CLIProxyAPI/CLIProxyAPI -config /CLIProxyAPI/config.yaml -claude-login -no-browser
   ```

## Alerts

Check the model list and the last hour of proxy logs. More than one refresh
failure line can describe a single attempt. More than five POST 5xx responses can
also mean an upstream outage. Use [the login procedure](#log-in-to-claude) only
after confirming a refused credential. Confirm fresh successful calls and both
windows clearing.
