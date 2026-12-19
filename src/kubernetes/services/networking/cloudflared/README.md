# cloudflared

The public ingress: an outbound tunnel from the Cloudflare edge to Traefik's `tunnel`
entrypoint, with no port open on the node. It is for whoever asks how `sig.news` or
`jterrazz.com` reaches a Mac with no public address. One workload, one secret, no
hostname of its own.

## Why it is here

The node has no public address and must not get one
([ADR-006](../../../../../docs/decisions/006-the-host-has-no-public-inbound-path.md)). An
outbound tunnel is how the internet reaches the public routes anyway: cloudflared dials
the edge, and the edge sends requests back through the connection it holds
([ADR-002](../../../../../docs/decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).
Cloudflare also terminates public TLS, caches and absorbs abuse before a request costs
the machine anything.

## How it works

```mermaid
sequenceDiagram
  participant C as Visitor
  participant E as Cloudflare edge
  participant D as cloudflared
  participant T as Traefik tunnel entrypoint
  participant U as Unit

  D->>E: dials out, QUIC on 7844, four connections
  C->>E: https://sig.news
  E->>D: request, down the tunnel

  D->>T: plain HTTP on 8090
  T->>U: the IngressRoute of that host
  U-->>C: response, back the same way
```

- **One catch-all rule.** The tunnel's remote config is a single rule to Traefik's
  `tunnel` entrypoint, converged by the platform deploy. The tunnel knows no hostname.
- **Hostnames live on the routes.** Each public host is a proxied CNAME to the one alias
  `tunnel.jterrazz.com`, written by [external-dns](../external-dns/README.md) off its
  IngressRoute
  ([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- **One replica, rolling.** A replica holds four redundant edge connections; during a
  rollout the old and the new connector serve together.

## Boundaries

- It reaches the edge and Traefik's `tunnel` entrypoint, nothing else: Traefik's `tunnel`
  entry is `to: [cloudflared]`, and a private route is never on that entrypoint.
- It serves no application traffic on port 2000. The kubelet and the prober
  use that port to check the tunnel.
- The token is its only secret, mounted as a file (`--token-file`), so it is in no
  environment variable and no argv.

## What was rejected

- **A public address with a firewall**: one mistake in a rule exposes the node; with no
  inbound path there is no rule to get wrong.
- **Public Hostname rules clicked into the Zero Trust UI**: the list of public hosts
  lived outside git until 2026-10-25. The deploy now overwrites the rules.
- **`hostNetwork`**: used until 2026-10-25 to dodge an OrbStack CNI reset of the tunnel
  handshake. A plain pod completed the handshake that day, so the host network and the
  namespace's privileged level went.
- **Restarting on `/ready`**: `/ready` answers 503 while no edge connection stands, which
  is an outage of Cloudflare or the network. Restarting changed nothing and hid the cause
  behind a crash loop, so liveness reads `/healthcheck`, the process alone.

## What can go wrong

- **The whole public estate depends on it.** A disconnected tunnel takes down every
  public journey at once, while every private host keeps working.
- **A machine outage looks the same from outside**: Cloudflare answers 530. On
  2026-12-15 an undervoltage reset of the Mac did exactly that for 22 minutes.
- **Keep a connector available during migrations.** On 2026-12-17 three
  sites returned 530 for five to six minutes. Kubernetes recorded two
  sandbox recreations after the first error
  ([Run a migration window](../../../../../docs/guides/run-a-migration-window.md)).
- **A rotated token is read once at start**: restart the Deployment after a rotation
  ([Rotate a credential](../../../../../docs/guides/rotate-a-credential.md)).
- **A second connector with the same token serves at once.** A tunnel load-balances up
  to four connectors, so a rehearsal cluster holding the real token takes real traffic.
  `kubectl scale -n networking-cloudflared deploy/cloudflared --replicas=0` takes one out.

## Not in code

Setting up a tunnel is done once, by the founder:

1. In Zero Trust, Networks, Tunnels, create a **Cloudflared** tunnel named
   `studio-infrastructure` and copy its token.
2. Store it as `CLOUDFLARE_TUNNEL_TOKEN` in Infisical, project `studio-infrastructure`,
   environment `prod`, folder `/services/networking/cloudflared`.
3. Store the account id, the tunnel id and the account token `studio-tunnel` in
   `/services/networking/cloudflared` as `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_TUNNEL_ID` and
   `CLOUDFLARE_TUNNEL_ADMIN_TOKEN`. The deploy uses the records token for
   the alias and the administration token for the catch-all.

The connector token only starts the connector: it can change no configuration. The
admin token is never mounted in the pod
([ADR-047](../../../../../docs/decisions/047-a-cloudflare-token-belongs-to-the-account-and-does-one-job.md)).
Verify a connection:

```bash
kubectl logs -n networking-cloudflared deploy/cloudflared --tail=30 | grep -E 'Registered|edge'
```

## Alerts

One check, and it is the estate's only critical infrastructure check: it decides the
public verdict at `health.jterrazz.com/healthz` together with the applications' own.

### tunnel-connected

Why: without an edge connection every public product is down for every visitor at once. It is critical because outsiders are affected now, and it says why the external monitors are red.

Respond: read the pod's log for `Registered` lines, then test outbound reachability of
the edge on 7844 and Traefik's readiness. Compare the public monitors before touching
any single application. Recovered when `/ready` answers 200 and the monitors are green.
