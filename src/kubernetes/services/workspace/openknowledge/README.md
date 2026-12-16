# OpenKnowledge

The estate's knowledge base: a live clone of `jterrazz/studio-knowledge`, with an editor
at `openknowledge.internal.jterrazz.com` and an MCP server the agents reach through
`agentgateway`. Two workloads: the server, whose image is built here, and its front door,
an agentgateway that holds the editor's password.

## Why it is here

The founder's and the agents' shared memory, as markdown in git: people edit it in the
browser, agents through MCP, and both land in the same repository, synced both ways.
Upstream ships an npm package and no image, so `upstream/Dockerfile` builds one
([Release](../../../../../docs/guides/release.md#images-built-here)).

## Boundaries

- The server has no authentication of its own, and both its MCP tools and its HTTP API
  write, delete, rename and restore. Only the front door (`openknowledge`, the workload
  that keeps the unit's name and Service) reaches it; its own NetworkPolicy admits the
  unit's pods and the prober's checks alone.
- The editor is on the tailnet behind basic auth (`upstream/front-door.yaml`): every path
  but `/health` and `/mcp` answers 401 without the founder's password. The route's smoke
  contract is that 401, so a lock that falls open fails the smoke test and the `web` check.
- `/mcp` is left off the tailnet's route (`except: [/mcp]`) and passes the front door
  without a password: its NetworkPolicy admits the gateway's pod and the prober alone,
  and the gateway, which holds the keys, is its whole boundary.
- The server answers only Hosts it knows. Its one listen entry, `OK_BIND`, is its own
  Service's full name, which a `hostAliases` entry resolves to every interface: the front
  door rewrites `/mcp`'s Host to it and the prober dials it, with no address (a `hazard:`
  in the manifest). The editor keeps Traefik's Host, the external URL.
- Readiness says the editor serves; a failed sync with GitHub is the `github-sync` check,
  so a failed pull never takes the editor off its route. Both read the server's own
  Service, past the front door.

## Not in code

- `GH_TOKEN` is the founder's own gh token, full scope, by his decision of 2026-12-13;
  it pushes to `jterrazz/studio-knowledge`. In `/services/workspace/openknowledge`.
- `WEB_HTPASSWD` is the editor's htpasswd line (`htpasswd -nB founder`, bcrypt), in the
  same folder; the password stays with the founder. Without the key the front door does
  not start and the editor answers 503: the route stays closed, never open. A new line
  reaches the pod at its next restart.
- The image tag is `<npm version>-<revision>`; a change to the Dockerfile ships by a new
  revision, never a rebuilt tag.
- Its volume holds the clone; GitHub holds the truth, and the nightly export holds a copy.

## Alerts

Compare editor readiness, the last successful GitHub pull and the MCP tool list.
Check sync conflicts before retrying. Verify a fresh pull and a successful read
through the affected endpoint.
