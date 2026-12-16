# Rename a host

How to move a hostname that clients already call without breaking one of
them: serve the old name beside the new one, count the calls it still
receives, and remove it when the count has been zero for seven days.

> **For:** whoever changes the hostname of a route, or the name of a contract a consumer injects.
> **Before:** [Names](../concepts/names.md), [Connections](../concepts/connections.md).
> **Next:** [Release](release.md), [Operate](operate.md#remove-a-public-route).

## When to use this

A route's host changes: a product is renamed, or a host that named its
software should name its contract instead. In December 2026 the model
gateway moved from `intelligence.internal.jterrazz.com` to
`gateway-ai.internal.jterrazz.com` and the MCP gateway from
`agentgateway.internal.jterrazz.com` to `gateway-mcp.internal.jterrazz.com`
by this procedure; it is the worked example below.

First ask whether the rename should happen at all. Some hosts are kept on
purpose and must never go through this guide
([Names](../concepts/names.md)):

- `registry.internal.jterrazz.com`: every image reference of every
  repository contains it.
- `signews.jterrazz.com` and `signews-next.jterrazz.com`: compiled into
  mobile builds that live in the App Store; the second goes only after a new
  store release and seven days at zero.
- `plan-api.internal.jterrazz.com`: Plan's authentication reads a path of
  its API URL as a base, so the API cannot live under the product's host.

## Why a twin and not a redirect

Three options exist, and two were rejected after being measured.

- **Rename in one deploy.** Rejected: the moved route leaves the old host
  unrouted, and any client not updated in the same second fails. During the
  cutover of 2026-12-15, signews-api called a Service name that no longer
  existed for about three hours (`ENOTFOUND`) because its consumer side
  moved in a later step than its provider.
- **Redirect the old host.** Rejected for machine clients: an API or MCP
  client that POSTs with an `Authorization` header does not follow a 308. A
  redirect is right only for a page a person opens in a browser, as
  `console.internal` and `portal.internal` were redirected to `os.internal`.
- **Serve both, count, remove at zero.** Kept. It costs one extra route for
  a while and breaks nobody.

"After one release" is not a removal rule either: clients outside the
cluster (a laptop's MCP config, a development config file, an agent's
brief) follow no release. Only a counter that stays at zero says nobody
calls anymore.

```mermaid
flowchart LR
  A["Deploy 1<br/>old host gains a twin entry<br/>retired-&lt;label&gt;"] --> B["Deploy 2<br/>original entry moves<br/>to the new host"]
  B --> C["Switch every client<br/>inside and outside the cluster"]
  C --> D{"Retired hosts panel:<br/>zero for 7 days?"}
  D -- no --> C
  D -- yes --> E["Deploy 3<br/>twin entry removed"]
```

## 1. List every client

Before touching a manifest, write down who calls the host. In the cluster:
`grep` the tree and each application repository for the host and for the
variable that carries it. Outside the cluster, the list the gateways
produced is the checklist: `~/.claude.json` and other MCP client configs,
development config files of applications, the agents' briefs in Paperclip,
`links` in Records, and bookmarks.

## 2. Add the twin, in its own deploy

In the unit's manifest, add a second `exposes` entry for the **old** host,
named `retired-<first label of the old host>`, pointing at the same workload
and port, with `smoke: false` so nothing of ours probes it:

```yaml
connections:
  exposes:
    - { name: web, kind: http, host: intelligence.internal.jterrazz.com, to: [tailnet] }
    - name: retired-intelligence
      kind: http
      host: intelligence.internal.jterrazz.com
      to: [tailnet]
      smoke: false
```

Merge and let it deploy. Nothing changes for any client yet: the point of
this deploy is that the twin exists before the original moves. Doing steps
2 and 3 in one deploy was measured at about 2 s of 404 on the old host.

## 3. Move the original entry

Change the original entry's `host` to the new name and deploy. Both hosts
now answer from the same workload. The route of the twin is
`<unit>-retired-<label>`, and Traefik labels its request counter per router
(`addRoutersLabels`), which is what makes the old host countable apart from
the new one.

If the host is an application's, grant the new host in
`src/kubernetes/policy/applications.yaml` first, and keep the old one
granted until step 6.

## 4. Move what the host carries with it

A host is rarely alone. Move each of these the same way, both served for a
while, never swapped:

- **An injected variable.** A contract's `capability.env` can inject both
  the old and the new variable while consumers migrate; a consumer reads the
  new one with a fallback, then the new one alone. This costs a chart
  version, since the catalog is packaged in the chart
  ([Release](release.md#2-publish-the-chart)).
- **A token audience.** The MCP gateway accepted the audiences `mcp-gateway`
  and `gateway-mcp` together until every client token was minted again.
- **A consumer and its provider** switch in the same window. This is the
  lesson of the three hours of `ENOTFOUND`: a rehearsal with stand-in
  applications did not see it, the real consumer did.

## 5. Switch the clients, then watch the counter

Update every client of step 1. Then open Grafana, **Host > Ingress**, row
**Retired hosts**: it shows the requests on each retired host over the last
seven days, and the time of the last one, whatever the dashboard's range.

## 6. Remove the twin at zero

When a retired host has counted no request for seven days in a row, delete
its `retired-*` entry, the host's grant if it had one, and for a public
host its DNS records by hand
([Operate](operate.md#remove-a-public-route)). In a tightly controlled
window the founder may shorten the wait, as on 2026-12-16 when every client
was known and switched the same day; the default stays seven days.

## Prove it

- After step 3: `curl` both hosts, both answer; `make smoke` is green.
- After step 5: the Retired hosts row shows the last request time stop
  advancing.
- After step 6: the old private host answers 404 or the public name stops resolving, `make render-diff` shows one
  route removed and nothing else, and no rule or dashboard names the old
  host (`grep` the tree).

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The old host 404s for a moment at step 3 | steps 2 and 3 landed in one deploy | harmless once past; next time split them |
| An application's render fails on the new variable | its pinned chart predates the catalog change | move the application's chart pin first |
| A client gets 401 on the new MCP host | its token carries the old audience | mint a new token with the new audience |
| The counter never reaches zero | an unlisted client | Traefik counts per route, not per caller: search the unit's own logs in VictoriaLogs for requests carrying the old host |
| The Retired hosts row is empty | no `retired-*` route exists, or router labels are off | check the entry's name and Traefik's `addRoutersLabels` |
