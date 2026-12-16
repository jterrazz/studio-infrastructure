# MCP gateway

agentgateway ([agentgateway.dev](https://agentgateway.dev), Apache-2.0, a Linux
Foundation project), the MCP gateway, private on the tailnet at
`gateway-mcp.internal.jterrazz.com`. Every MCP server the founder and his agents use sits
behind it, in groups; a client is a Kubernetes ServiceAccount, admitted to the groups its
rules open and the tools they allow, nothing else. The concept is
[MCP](../../../../../docs/concepts/mcp.md); the decision, and why not ToolHive, Obot or
ContextForge, is
[ADR-038](../../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md).

The host names the contract a client configures, never the software. The unit is named
after its software, as every Service is (ADR-037): it was `mcp-gateway` until 2026-12-15,
a name that only repeated its role beside the host. `agentgateway.internal.jterrazz.com`,
the former host, is served beside the new one (no redirect: an MCP client POSTs with its
token) until its route counts no request for 7 days ([TODO](../../../../../TODO.md),
Retired names).

```text
founder's Claude Code ─┐ token of mcp-client-founder           ┌─► openknowledge
Paperclip's agents ────┼─► gateway-mcp.internal…/studio/mcp ───┤   (inactive: plan, github, grafana)
mcporter, CLIs ────────┘ token of mcp-client-agents            └
the prober (in cluster) ── its projected token, tools/list only
                          gateway-mcp.internal…/home/mcp ────►  (inactive: gmail, calendar, drive)
```

One workload, `agentgateway`: one Rust binary, whose whole catalogue is
`upstream/config.yaml`, mounted read-only. No database, no state, no session.

## Boundaries

- It is the only way to an MCP server: each upstream's MCP entry is `to: [agentgateway]`
  and left off every route (`except`). OpenKnowledge's `/mcp` answers 404 on the
  tailnet. Plan's server stays on its `api` route, behind Plan's own key, until the
  gateway holds that key (`upstream/inactive.yaml`).
- It holds the upstreams' credentials; a client never sees one, and its own token never
  reaches a server.
- It hosts no stdio server and brokers no OAuth to SaaS servers; Paperclip's agents use
  Paperclip's API natively, the founder its OAuth endpoint (`/mcp/paperclip`).
- One dead upstream leaves its group without an error (`failOpen`): the gateway's
  `mcp` check, once the prober carries its token, is what sees it (Health, below).

## The catalogue is the config

`upstream/config.yaml` is the answer to "what can each agent reach":

- **A group** is an entry of `mcp.endpoints`: its path (`/studio/mcp`), its servers, and
  its two rule lists. Its servers are multiplexed into one, their tools prefixed by the
  server's name (`openknowledge_search`). A group with no server answers 500, so the
  `home` group waits, whole, in `upstream/inactive.yaml`.
- **A client** is a ServiceAccount: `mcp-client-founder` and `mcp-client-agents`, rendered
  in `platform-ai` from `connections.clients`, and the prober's own (`studio-prober` in
  its namespace). Its token has audience `gateway-mcp` (the host's word; `mcp-gateway`, the audience of
  the tokens minted on 2026-12-15, is accepted beside it until they are re-minted) and is checked offline against
  the cluster's public key, written in the file (`jwtAuth.jwks`).
- **Who enters a group** is its `authorization` rules (namespace and ServiceAccount):
  anyone else gets 403, a missing, forged, expired or wrongly addressed token 401.
- **What a client may call** is its `mcpAuthorization` rules, in CEL
  (`mcp.tool.target`, `mcp.tool.name` without the prefix, `mcp.methodName`). A tool no
  rule allows is neither listed nor callable (`unknown resource`). Today:

  | Client               | `studio`                                                                 | `home` |
  | -------------------- | ------------------------------------------------------------------------ | ------ |
  | `mcp-client-founder` | every tool                                                               | every tool |
  | `mcp-client-agents`  | OpenKnowledge, the 14 tools its allow-list names (not `delete`, `move`, `restore_version`, `import`, `install`, nor any tool a new version adds) | none (403) |
  | `studio-prober`      | `tools/list` alone                                                       | `tools/list` alone |

- **An upstream's credential** (Plan's key, a GitHub token) lives in Infisical
  `/services/ai/agentgateway`, is mounted under `/secrets/` by `secretFiles` and reaches
  the server through `backendAuth`; Grafana's token is its own server's.

`src/kubernetes/services/ai/agentgateway/tests/config.test.sh` (`make check`, Check) holds the files to the
tree: every server a unit declares is a target or inactive, at its unit's Service, port
and path; the gateway consumes each; the rules name the clients the manifest renders;
no key hash is left. Adding a server is [Expose an MCP](../../../../../docs/guides/expose-an-mcp.md).
agentgateway sends a hostname target its own name as Host, over any header rule: a server
that guards its Host must accept its own Service name (OpenKnowledge does, through
`OK_BIND`). It expands environment variables across the whole file: a literal dollar
sign is written doubled. Validate before pushing, with the pinned binary and every file
under `/secrets/` present: `agentgateway -f config.yaml --validate-only`.

## Inactive servers

`upstream/inactive.yaml` holds the servers whose credential does not exist yet, each
with the exact Infisical key and folder, where to create it, and the narrowest scope
that works. Nothing mounts it. What the founder creates:

| Server   | Key                             | Infisical folder                  | Scope                                                                                     |
| -------- | ------------------------------- | --------------------------------- | ----------------------------------------------------------------------------------------- |
| plan     | `PLAN_API_KEY`                  | `/services/ai/agentgateway`        | a personal key of a dedicated user `agentgateway`, member of the agents' teams alone       |
| github   | `GITHUB_MCP_TOKEN`              | `/services/ai/agentgateway`        | fine-grained PAT, chosen repositories; Metadata, Contents, Actions read; Issues, Pull requests read and write |
| grafana  | `GRAFANA_SERVICE_ACCOUNT_TOKEN` | `/services/telemetry/grafana-mcp` | a service account `mcp-grafana`, role Viewer; the server runs `--disable-write`           |
| gmail, calendar, drive | `GOOGLE_ADC_JSON` | `/services/ai/agentgateway`        | an `authorized_user` file: `gmail.readonly`, `calendar.events.readonly`, `calendar.calendarlist.readonly`, `drive.readonly` |

### Activate a server

One pull request, after the key exists in Infisical:

1. its `target` joins its group's `targets` in `config.yaml` (for `home`, the group from
   `inactive.yaml`'s `groups` first), and its `rules` join the group's `mcpAuthorization`;
2. its key joins `secretFiles` in `manifest.yaml` (`/secrets/<KEY>: <KEY>`), unless the
   server holds it;
3. what its `manifest:` line says: a `consumes` (`internet` for GitHub and Google), the
   unit `services/telemetry/grafana-mcp` from `unitManifest`, Plan's `except: [/mcp]`;
4. the entry leaves `inactive.yaml`; `make check` proves the rest.

## Clients

A client's token is minted on studio-vm-linux, where every client runs, by the cluster's admin,
straight into `~/.config/studio-mcp/keys.env` (0600, sourced by `~/.zprofile`), never
printed. One year; an expired token is a plain 401.

```sh
# value: one line per client; a failed mint writes nothing (the line is appended only when T is set).
mint() { T=$(ssh jterrazz.agent@100.122.88.89 "export PATH=\$HOME/.orbstack/bin:\$PATH; \
  orb -m studio-infrastructure sudo k3s kubectl -n platform-ai create token $1 \
  --audience gateway-mcp --duration 8760h </dev/null") && [ -n "$T" ] \
  && sed -i '' "/^$2=/d" ~/.config/studio-mcp/keys.env \
  && printf '%s=%s\n' "$2" "$T" >> ~/.config/studio-mcp/keys.env; unset T; }
mint mcp-client-founder MCP_TOKEN_FOUNDER
mint mcp-client-agents MCP_TOKEN_AGENTS
```

**The founder's Claude Code** (user scope):

```sh
claude mcp remove --scope user studio
claude mcp add --scope user --transport http studio https://gateway-mcp.internal.jterrazz.com/studio/mcp \
  --header 'Authorization: Bearer ${MCP_TOKEN_FOUNDER}'
```

**mcporter** (`~/.mcporter/mcporter.json`): the token stays a reference, resolved at
run time, so a generated CLI holds none.

```sh
npx mcporter config add studio https://gateway-mcp.internal.jterrazz.com/studio/mcp \
  --header 'Authorization=Bearer ${MCP_TOKEN_FOUNDER}' --scope home
npx mcporter list studio --status --json --exit-code   # counts.ok, and an exit code
npx mcporter list studio                                # the tools, with their signatures
npx mcporter call studio.openknowledge_search query="…"
npx mcporter generate-cli studio --bundle ~/bin/studio.js
```

**Paperclip's agents** (the `claude_local` adapter on studio-vm-linux): a config file of their
own, and the adapter's extra arguments. Paperclip adds `--strict-mcp-config` when it
injects servers of its own, which drops the user scope: the file is what survives it.

```sh
cat > ~/.config/studio-mcp/agents.mcp.json <<'EOF'
{"mcpServers":{"studio":{"type":"http","url":"https://gateway-mcp.internal.jterrazz.com/studio/mcp","headers":{"Authorization":"Bearer ${MCP_TOKEN_AGENTS}"}}}}
EOF
chmod 600 ~/.config/studio-mcp/agents.mcp.json
```

Each agent: `adapterConfig.extraArgs` gains `--mcp-config
/Users/jterrazz.ops/.config/studio-mcp/agents.mcp.json`, and `MCP_TOKEN_AGENTS` reaches its
process (the runs source `keys.env`).

**Revoking** a client is removing its ServiceAccount from the group's `authorization`
rule: validation is offline, so deleting the ServiceAccount revokes nothing. A lost
token is a new one minted and the rule's name changed. Every client runs on studio-vm-linux as
`jterrazz.ops`, so one Unix user can read both tokens: the split names who called what,
it is not isolation.

**The prober** carries a projected token (`audience: gateway-mcp`) once its manifest and
the chart can mount one; until then its `mcp` checks dial each server directly.

## The UI

`https://gateway-mcp.internal.jterrazz.com/ui`, user `admin@jterrazz.com`, the password
`UI_PASSWORD` in `~/.config/studio-mcp/keys.env` on studio-vm-linux. Its htpasswd line lives
in Infisical, `/services/ai/agentgateway` `UI_HTPASSWD`, mounted as a file. The UI shows
the groups, their servers and policies, the raw config, and a playground. It edits
nothing: the config is a read-only ConfigMap mount, so a save fails; a change is a pull
request here.

## Health

- `gateway-answers`: `/health`, a direct response of the config: listener up, file loaded.
- `config-synchronized`: `agentgateway_config_synchronized` from the scrape of `15020`.
- `/metrics` on `15020` (scraped): `agentgateway_requests_total{reason}` (`JwtAuth`,
  `Authorization`, `MCP`, `Upstream`) and `agentgateway_mcp_requests_total{server,
  resource}`, each with `client`, the ServiceAccount, refusals included.
- The committed JWKS against the cluster's: `specs/specs/cluster/agentgateway`
  (`make smoke`). Rebuilt without `/var/lib/rancher/k3s/server/tls/service.key`, the
  cluster signs with another key and every client gets 401 until `jwks` is replaced
  with `kubectl get --raw /openid/v1/jwks`.

## Not in code

- The client tokens, in `~/.config/studio-mcp/keys.env` on studio-vm-linux (above).
- Its upstreams' and the UI's secrets, in `/services/ai/agentgateway`.
- claude.ai's web connectors stay outside: every client runs on the tailnet.

## Operations

```bash
kubectl logs -n platform-ai deploy/agentgateway --tail=50     # one line per request, with `client`
kubectl port-forward -n platform-ai deploy/agentgateway 15000  # the admin port: config_dump, never exposed
```

- **Upgrade**: bump the tag; `agentgateway -f config.yaml --validate-only`.

## Alerts

For a failed gateway check, read the configuration synchronization result and the
last rejected route. Compare the running revision with the expected one. Verify
the health endpoint and a permitted tool listing without invoking a tool.
