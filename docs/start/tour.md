# A tour of the estate

This tour follows three journeys through the running system: a visitor's
request, a merged change, and a failure that becomes a message. Each stop
names the file that makes it happen, so that by the end you can open the
repository and recognise what you see. It takes about twenty minutes and
needs nothing installed.

> **For:** someone who has never seen the project. **Before:** the
> [README](../../README.md). **Next:** [Your first change](first-change.md)
> to touch it, or [Architecture](../concepts/architecture.md) for the same
> ground as a map.

## What you are looking at

One Mac mini runs a Linux virtual machine. The virtual machine runs k3s, a
small Kubernetes. On it live three public products (Signews, the founder's
portfolio, spwn), the tools the founder and his agents work in, and the
telemetry that watches all of it. Everything is described by files in git,
and this repository is most of them.

Keep two words in mind. A **service** is a third-party tool, described
here. An **application** is the founder's own code, described in its own
repository. Both are **units**: one folder, one `manifest.yaml`.

## Journey one: a visitor opens sig.news

```mermaid
sequenceDiagram
  participant V as Visitor
  participant CF as Cloudflare edge
  participant T as cloudflared
  participant R as Traefik
  participant W as signews-web

  V->>CF: https://sig.news
  CF->>T: down a tunnel the cluster opened
  T->>R: entrypoint "tunnel"
  R->>W: the route for host sig.news

  W-->>V: the page
```

1. **DNS.** `sig.news` resolves to Cloudflare. Nobody typed that record: the
   `external-dns` service wrote it when the route appeared.
2. **The tunnel.** The node has no public address. `cloudflared`, a pod,
   keeps a connection open to Cloudflare from the inside, and requests come
   down it. Open `src/kubernetes/services/networking/cloudflared/`.
3. **The door.** Traefik receives the request on an entrypoint reserved for
   the tunnel, and finds the route whose host is `sig.news`.
4. **The route.** That route exists because signews-web's manifest, in its
   own repository, says `host: sig.news` and `to: [internet]`, and because
   this repository's policy file grants that hostname to that application.
   Open `src/kubernetes/policy/applications.yaml`.
5. **The response.** The site returns the page through the same chain.
   Its Record lists `internet` as its dependency. There is no direct
   pod-to-pod flow to signews-api. For an example of a two-sided flow,
   follow the gateway to OpenKnowledge in [Connections](../concepts/connections.md).

The private side works the same way with a different door: open
`https://grafana.internal.jterrazz.com` from a device on the tailnet and you
arrive on Traefik's other entrypoint, which the tunnel cannot reach.
[Networking](../concepts/networking.md) has both paths.

## Journey two: a change reaches production

Suppose Grafana needs more memory.

```mermaid
flowchart LR
  edit["Edit one line:<br/>services/telemetry/grafana"] --> pr["Pull request"]
  pr --> check["Check:<br/>lint, chart tests,<br/>upgrade on a throwaway cluster"]
  check --> merge["Merge"]
  merge --> deploy["Deploy:<br/>helmfile on the node"]
  deploy --> verify["Verify:<br/>the live platform,<br/>from two vantages"]
```

1. **The edit.** One number in the unit's folder. Nothing else in the
   repository names Grafana's memory.
2. **The check.** CI renders every unit, runs the charts' tests, and
   rehearses the upgrade on a disposable cluster: the pull request base is
   deployed, then the new one on top.
3. **The deploy.** After the merge, the same pipeline joins the tailnet and
   runs the helmfile on the node. The helmfile lists no service: it reads
   the folders. A vendor chart gets a separate companion release for the
   policies, storage and Record.
4. **The proof.** A test suite then questions the live cluster from inside
   the tailnet and from the plain internet: do the routes answer, are the
   private hosts really private, is every volume bound.

An application travels a parallel road from its own repository, through the
chart this repository publishes. [Delivery](../concepts/delivery.md) has
both.

## Journey three: something breaks at night

Suppose signews-api stops answering.

```mermaid
flowchart TB
  manifest["signews-api's manifest:<br/>health.checks"] --> record["Its Record,<br/>in the cluster"]
  record --> prober["studio-prober<br/>calls the API every minute"]
  prober --> metric["A metric:<br/>this check is failing"]
  metric --> grafana["Grafana:<br/>one generic rule"]
  grafana --> relay["studio-alerts"]
  relay --> slack["Slack: one message,<br/>edited until resolved"]

  healthz["health.jterrazz.com/healthz"] -->|GET| prober
  monitor["External monitor, once configured"] --> healthz
  monitor --> founder(["The founder"])
  slack --> founder
```

1. **The declaration.** The application said what healthy means, in its own
   manifest. Nobody registered it with a monitoring system.
2. **The probe.** The prober lists every unit's Record and runs what it
   finds. A unit deployed yesterday is checked today.
3. **The rule.** One Grafana rule covers service checks. Detail checks explain
   failures in Studio OS. After
   the failure has lasted its confirmation time, it fires.
4. **The message.** A small relay turns it into one Slack message that says
   who is affected and what to do first, and edits that same message when
   the problem ends.
5. **The outside witness.** If the whole Mac were down, none of the above
   would run. The [external monitor](../guides/connect-alert-monitors.md)
   must be configured separately. The public endpoint returns 200 only
   with a fresh verdict and no confirmed critical service failure.

[Health](../concepts/health.md) and [Alerting](../concepts/alerting.md)
explain the choices, and the [alert catalogue](../reference/alerts.md) lists
every alert with its reason.

## Open the repository

Now the tree should read like a table of contents.

| You open | You find |
| --- | --- |
| `src/kubernetes/services/` | seven folders, one per capability; inside, one folder per tool, each with a manifest and a README |
| `src/kubernetes/host/` | the dashboards and rules for what no single tool owns |
| `src/kubernetes/charts/manifest/` | the chart that turns any manifest into Kubernetes objects |
| `src/kubernetes/charts/cluster/` | namespaces, permissions and the admission rules |
| `src/kubernetes/policy/` | what the platform grants each application |
| `src/ansible/` | how the machine itself is configured |
| `specs/` | the questions asked of the live cluster after every deploy |
| `docs/decisions/` | why each choice was made, one record per decision |

Pick any service, read its `README.md`, then its `manifest.yaml`. The README
says why the tool is here and what can go wrong; the manifest says the rest.

## Where to go next

- To change something safely: [Your first change](first-change.md).
- To understand the reasoning: [Principles](../concepts/principles.md).
- To add your own application:
  [Add an application](../guides/add-an-application.md).
