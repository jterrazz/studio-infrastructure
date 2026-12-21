# ADR-047: A Cloudflare token belongs to the account and does one job

**Status:** Accepted
**Date:** 2026-12-18

## Context

Two user tokens did everything. One edited DNS on the public zones and the
tunnel's configuration, and was read by both external-dns and the deploy.
The other was cert-manager's. A user token belongs to a person's profile: it
is listed away from the account, and its ceiling is whatever that person can
do. The token a pod held in memory could rewrite where every public request
went.

## Decision

Five account-owned tokens, each named `studio-<job>` and scoped to that job.

| Token | Job | Stored as |
| --- | --- | --- |
| `studio-mcp` | the MCP gateway reads zone data | `/services/ai/agentgateway`, `CLOUDFLARE_MCP_TOKEN` |
| `studio-tunnel` | the deploy edits the tunnel's configuration | `/services/networking/cloudflared`, `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` |
| `studio-security` | the deploy applies the edge filters | `/host`, `CLOUDFLARE_SECURITY_TOKEN` |
| `studio-dns` | external-dns and the deploy write records | `/services/networking/external-dns`, `CLOUDFLARE_RECORDS_TOKEN` |
| `studio-certificates` | cert-manager answers DNS-01 | `/services/networking/cert-manager`, `CLOUDFLARE_DNS01_TOKEN` |

- **Account tokens only.** Cloudflare API clients use account tokens.
- **A token follows the unit it configures.** Only the account-wide edge
  policy stays in `/host`. The connector receives only its runtime token.
- **The two DNS tokens stay two**, with identical permissions, so each is
  revoked alone.
- **The connector's credential is not one of them**: it starts cloudflared
  and can change nothing.

The permissions of each are in
[Outside the repository](../reference/outside.md#cloudflare).

## Consequences

- Neither DNS token authorizes tunnel configuration or firewall edits.
- Five values to rotate where there were two
  ([Rotate a credential](../guides/rotate-a-credential.md)).
- A token is found in one list, under the account.
- The DNS tokens cover all zones. A new zone needs no token change, and a
  zone added to the account is writable by both from its first minute.

## Revisions

Revised 2026-12-19: the tunnel and certificate keys follow the service each configures. The gateway has a separate read-only token.

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the founder's console changes of 2026-12-17 and
2026-12-18.
