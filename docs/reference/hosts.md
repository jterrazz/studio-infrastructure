# Hosts

Every hostname the estate answers at, who reaches it and which unit serves it.
For someone holding a URL who needs its owner, or planning a route who needs
to know what is taken. Why a host is named as it is belongs to
[Names](../concepts/names.md) and
[ADR-045](../decisions/045-names-and-paths-follow-one-grammar.md).
How a request reaches it is
[Networking](../concepts/networking.md).

Sources: the `connections.exposes` of every service manifest under
`src/kubernetes/services/`, and the `hosts` of
`src/kubernetes/policy/applications.yaml`.

## The rule

Internal hosts follow their tools or products. For example, the model
gateway is `cli-proxy-api` and the MCP gateway is `agentgateway`.
[Names](../concepts/names.md) lists the exceptions.

Three zones decide who can reach a host:

| Zone | Reached from | Certificate |
| --- | --- | --- |
| `*.internal.jterrazz.com` | the tailnet alone | the zone's wildcard, issued by cert-manager |
| `*.staging.jterrazz.com` | the tailnet alone | the zone's wildcard |
| any other host | the internet, through the Cloudflare tunnel | Cloudflare's edge |

## Every host

Run `make -s generate VIEW=hosts` to compare routes with application grants and their audiences.

An application's row says only that the platform grants it the host. What it
serves there is in its own repository, and live in its Record
([Records](records.md)).

## The exceptions that are kept

Each of these breaks the rule above on purpose.

- **`signews.jterrazz.com`** serves the Signews API under the founder's own
  domain, not under `sig.news`. The mobile application calls it, and a
  domain the founder owns outlives the site.
- **`signews-next.jterrazz.com`** is a second public name of the same API.
  The App Store build 4.0.0 still calls it. Keep the host until that build is replaced.
- **`signews.internal.jterrazz.com`** keeps the product's label rather than
  `signews-api`: a product carries one label in every zone.
- **`registry.internal.jterrazz.com`** stays fixed. Every in-house image
  and the published manifest chart use that hostname.

For a Model Context Protocol client of the studio gateway, use a path of
`agentgateway.internal.jterrazz.com`
([Gateways](../concepts/gateways.md#the-mcp-door)).

Renaming a host without breaking a client is
[Rename a host](../guides/rename-a-host.md).
