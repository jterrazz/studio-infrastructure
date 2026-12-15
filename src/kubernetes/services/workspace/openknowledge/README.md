# OpenKnowledge

The estate's knowledge base: a live clone of `jterrazz/studio-knowledge`, with an editor
at `openknowledge.internal.jterrazz.com` and an MCP server the agents reach through
`mcp-gateway`. One workload; its image is built here.

## Why it is here

The founder's and the agents' shared memory, as markdown in git: people edit it in the
browser, agents through MCP, and both land in the same repository, synced both ways.
Upstream ships an npm package and no image, so `upstream/Dockerfile` builds one
([Release](../../../../../docs/guides/release.md#images-built-here)).

## Boundaries

- The editor is on the tailnet; `/mcp` is left off that route (`except: [/mcp]`) and
  admits the gateway's pod alone. The MCP server has no authentication and its tools
  write, delete and import, so the gateway is its whole boundary.
- It answers only Hosts it knows. Its one listen entry, `OK_BIND`, is its own Service's
  full name, which a `hostAliases` entry resolves to every interface: the gateway reaches
  it by that name, with no adapter and no address (a `hazard:` in the manifest).
- Readiness says the editor serves; a failed sync with GitHub is the `github-sync` check,
  so a failed pull never takes the editor off its route.

## Not in code

- `GH_TOKEN` is the founder's own gh token, full scope, by his decision of 2026-12-13;
  it pushes to `jterrazz/studio-knowledge`. In `/services/workspace/openknowledge`
  (today `/openknowledge`).
- The image tag is `<npm version>-<revision>`; a change to the Dockerfile ships by a new
  revision, never a rebuilt tag.
- Its volume holds the clone; GitHub holds the truth, and the nightly export holds a copy.
