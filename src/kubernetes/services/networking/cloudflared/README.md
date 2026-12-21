# cloudflared

The public entrance of the estate: a tunnel that the cluster opens towards
Cloudflare. Visitors reach `sig.news` or `jterrazz.com` through it, on a Mac with
no public address and no open port.

## Why it is here

The machine must have no public way in
([ADR-006](../../../../../docs/decisions/006-the-host-has-no-public-inbound-path.md)).
So the connection starts from the inside. cloudflared calls Cloudflare and keeps
the line open, and Cloudflare sends the visitors' requests back down that line
([ADR-002](../../../../../docs/decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).

Cloudflare also terminates public TLS, caches pages and absorbs abuse before a
request costs the machine anything.

## How it works

```mermaid
sequenceDiagram
  participant C as Visitor
  participant E as Cloudflare edge
  participant D as cloudflared
  participant T as Traefik, tunnel entrypoint
  participant U as Unit

  D->>E: calls out, QUIC on 7844, four connections
  C->>E: https://sig.news
  E->>D: the request, down the tunnel

  D->>T: plain HTTP on 8090
  T->>U: the route of that host
  U-->>C: the answer, back the same way
```

- **The tunnel knows no hostname.** Its configuration is a single rule: send
  everything to Traefik's `tunnel` entrypoint. The platform deploy writes it.
- **Hostnames live on the routes.** Each public host is a DNS record pointing to
  one alias, `tunnel.jterrazz.com`. [external-dns](../external-dns/README.md)
  writes it from the route
  ([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- **One replica is enough.** It holds four connections. During a rollout, the old
  and the new pod serve together.

## Boundaries

- **It reaches Cloudflare and Traefik's `tunnel` entrypoint, nothing else.** A
  private route is never on that entrypoint.
- **Port 2000 carries no visitor.** The kubelet and the prober use it to check the
  tunnel, and VictoriaMetrics scrapes `/metrics` on it.
- **The token is its only secret.** It is mounted as a file, so it appears in no
  environment variable and no command line.

## What was rejected

- **A public address behind a firewall.** One mistake in a rule would expose the
  machine. With no way in, there is no rule to get wrong.
- **Hostnames typed in Cloudflare's console.** Until 25 October 2026 the list of
  public hosts lived outside git. The deploy now overwrites it.
- **The host network.** It worked around a reset of the tunnel's handshake by
  OrbStack until 25 October 2026. A normal pod connected that day, so the
  privilege was removed.
- **Restarting the pod when the tunnel is down.** `/ready` answers 503 when
  Cloudflare or the network is out. A restart fixed nothing and hid the cause.
  Liveness reads `/healthcheck`, which only says that the process runs.

## What can go wrong

- **Every public site depends on it.** If the tunnel drops, all of them go down at
  once while the private ones keep working.
- **A dead machine looks the same from outside.** Cloudflare answers 530 in both
  cases. A drop in voltage did that for 22 minutes on 15 December 2026.
- **A migration can cut the only connector.** On 17 December 2026 three sites
  answered 530 for five to six minutes. Kubernetes recorded two sandbox
  recreations after the first error. Keep a connector available
  ([Run a migration window](../../../../../docs/guides/run-a-migration-window.md)).
- **A new token is read only at start.** Restart the Deployment after a rotation
  ([Rotate a credential](../../../../../docs/guides/rotate-a-credential.md)).
- **A second connector with the same token takes real traffic at once.** This is
  true of a rehearsal cluster too. To take one out:
  `kubectl scale -n networking-cloudflared deploy/cloudflared --replicas=0`.

## Not in code

The founder creates the tunnel once:

1. In Zero Trust, Networks, Tunnels, create a **Cloudflared** tunnel named
   `studio-infrastructure` and copy its token.
2. In Infisical, project `studio-infrastructure`, environment `prod`, folder
   `/services/networking/cloudflared`, store it as `CLOUDFLARE_TUNNEL_TOKEN`.
3. In the same folder, store `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_TUNNEL_ID` and
   `CLOUDFLARE_TUNNEL_ADMIN_TOKEN`, which is the account token `studio-tunnel`.

The first token only starts the connector and can change no configuration. The
admin token writes the single rule, and is never mounted in the pod
([ADR-047](../../../../../docs/decisions/047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
The alias itself is written with a third token, the one for DNS records.

Verify a connection:

```bash
kubectl logs -n networking-cloudflared deploy/cloudflared --tail=30 | grep -E 'Registered|edge'
```

## Alerts

This check counts in the
[public verdict](../../telemetry/README.md#the-public-verdict), with
the critical checks of the applications. No rule reads the scraped metrics:
`cloudflared_tunnel_ha_connections` at zero is the same fact as this check. A scrape
that stops answering is
[`host-scrape-target-down`](../../../host/README.md#host-scrape-target-down).

### tunnel-connected

Why: no connection to Cloudflare is left, so every public site is down for every visitor. Critical because people outside are affected now. It also explains why the external monitors are red.

Respond: compare the public monitors before touching any single application. Read
the pod's log for `Registered` lines. Then test the way out to Cloudflare on port
7844, and Traefik's readiness. Recovered when `/ready` answers 200 and the
monitors are green.
