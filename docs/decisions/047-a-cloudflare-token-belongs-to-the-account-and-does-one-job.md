# ADR-047: A Cloudflare token belongs to the account and does one job

**Status:** Accepted
**Date:** 2026-12-18

## Context

Two user tokens did everything at Cloudflare. One edited DNS on the public zones and
the tunnel's configuration, and both external-dns and the deploy read it. The other
was cert-manager's.

- **A user token belongs to a person's profile.** It is listed away from the account,
  and it can do up to whatever that person can.
- **A pod held too much.** The token in external-dns's memory could rewrite where
  every public request went.

## Decision

Five tokens, owned by the account, each named `studio-<job>` and limited to that job.

| Token | Job | Stored as |
| --- | --- | --- |
| `studio-mcp` | the MCP gateway reads zone data | `/services/ai/agentgateway`, `CLOUDFLARE_MCP_TOKEN` |
| `studio-tunnel` | the deploy edits the tunnel's configuration | `/services/networking/cloudflared`, `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` |
| `studio-security` | the deploy applies the edge filters | `/host`, `CLOUDFLARE_SECURITY_TOKEN` |
| `studio-dns` | external-dns and the deploy write records | `/services/networking/external-dns`, `CLOUDFLARE_RECORDS_TOKEN` |
| `studio-certificates` | cert-manager answers DNS-01 | `/services/networking/cert-manager`, `CLOUDFLARE_DNS01_TOKEN` |

- **Every Cloudflare API client uses an account token**, never a user token.
- **A token is stored with the unit it configures.** Only the account-wide edge policy
  stays in `/host`. The connector receives only its runtime token.
- **The two DNS tokens stay two**, with identical permissions, so that each can be
  revoked alone.
- **The connector's credential is not one of the five.** It starts cloudflared and can
  change nothing.

[Outside the repository](../reference/outside.md#cloudflare) lists the permissions of
each.

## Consequences

- **Neither DNS token can edit the tunnel or the firewall.**
- **There are five values to rotate** where there were two
  ([Rotate a credential](../guides/rotate-a-credential.md)).
- **All tokens are in one list**, under the account.
- **The DNS tokens cover every zone.** A new zone needs no token change, and both can
  write to it from its first minute.

## Revisions

Revised 2026-12-19: the tunnel and certificate keys follow the service each configures. The gateway has a separate read-only token.

Accepted by the owner on 2026-12-18.

Written 2026-12-18 from the founder's console changes of 2026-12-17 and
2026-12-18.
