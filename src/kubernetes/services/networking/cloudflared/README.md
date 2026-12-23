# cloudflared

The public entrance. It opens a tunnel from the Mac to Cloudflare, and visitors to
`sig.news` or `jterrazz.com` come back down it.

## Why it is here

A home machine should not listen on the internet. So the connection starts from inside:
cloudflared calls Cloudflare and keeps the line open
([ADR-002](../../../../../docs/decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).
With no way in, there is no firewall rule to get wrong.

Cloudflare also handles public certificates, caches pages and absorbs abuse before a
request costs the Mac anything.

## How it works

- **It sends everything to one place**, Traefik's `tunnel` door. It knows no hostname.
- **Each site is a DNS record** pointing to one alias, `tunnel.jterrazz.com`.
  [external-dns](../external-dns/README.md) writes it.
- **One copy is enough.** It holds four connections to Cloudflare. During an update, the
  old and the new copy serve together.
- **It restarts only if its own process hangs.** Losing Cloudflare is not a reason: a
  restart would fix nothing and hide the cause.

## Its limits

- **It reaches Cloudflare and Traefik's public door, nothing else.** Private routes are not
  on that door.
- **Its token is a mounted file**, so it appears in no environment variable and no command
  line.

## What can go wrong

- **All public sites go down together** if the tunnel drops. The private ones keep working.
- **A dead Mac looks the same from outside.** Cloudflare answers 530 in both cases.
- **A migration can cut the only connection.** On 17 December 2026 three sites were down
  for five to six minutes. Keep one copy running
  ([Run a migration window](../../../../../docs/guides/run-a-migration-window.md)).
- **A new token is read only at start.** Restart the Deployment after changing it.
- **A second cluster with the same token takes real visitors at once**, even a rehearsal.
  Take it out with
  `kubectl scale -n networking-cloudflared deploy/cloudflared --replicas=0`.

To see whether it is connected:

```bash
kubectl logs -n networking-cloudflared deploy/cloudflared --tail=30 | grep -E 'Registered|edge'
```

A `Registered` line means a connection was accepted.

## Set up by hand, once

In Cloudflare, under Zero Trust, Networks, Tunnels, the maintainer creates a **Cloudflared**
tunnel named `studio-infrastructure`, then stores its token in Infisical. The deploy does
the rest and overwrites any change made in the console.

It uses two tokens. One starts the tunnel and can change nothing. The other writes the
tunnel's single rule and never enters the pod.
[Outside the repository](../../../../../docs/reference/outside.md#cloudflare) lists them.

## Alerts

This check is the one critical check of this repository. It counts in the
[answer the outside monitor reads](../../telemetry/health/README.md#what-it-answers).
If its metrics stop arriving, that is
[`host-scrape-target-down`](../../../host/README.md#host-scrape-target-down).

### tunnel-connected

Why: no connection to Cloudflare is left, so every public site is down for every visitor. Critical because people outside are affected now. It also explains why the external monitors are red.

Respond: compare the public monitors before touching any single application. Read
the pod's log for `Registered` lines. Then test the way out to Cloudflare on port
7844, and Traefik's readiness. Recovered when `/ready` answers 200 and the
monitors are green.
