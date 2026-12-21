# A tour of the estate

Three journeys through the running system: a visitor's request, a change, and
a failure that becomes a message. At each stop you get the name of the file
that makes it happen. Twenty minutes, nothing to install.

> Next: [Your first change](first-change.md) to try it, or
> [Principles](../concepts/principles.md) for the reasoning.

## Before you start

One Mac mini runs a Linux virtual machine. The machine runs k3s, a small
Kubernetes. On it live three public products (Signews, a portfolio, spwn), the
tools the founder and their AI agents work with, and what watches over all of
it.

Three words are enough to follow:

- a **service** is someone else's tool, described in this repository;
- an **application** is the founder's own code, described in its own;
- both are **units**: one folder, one `manifest.yaml`.

## Journey one: a visitor opens sig.news

```mermaid
sequenceDiagram
  participant V as Visitor
  participant CF as Cloudflare
  participant T as cloudflared
  participant R as Traefik
  participant W as signews-web

  V->>CF: https://sig.news
  CF->>T: down a tunnel the cluster opened
  T->>R: on the public entrance
  R->>W: the route for sig.news

  W-->>V: the page, by the same way
```

1. **The name.** `sig.news` leads to Cloudflare. Nobody typed that DNS record:
   a service called `external-dns` wrote it when the route appeared.
2. **The tunnel.** The machine has no public address. A pod, `cloudflared`,
   keeps a connection open to Cloudflare from the inside, and requests come
   down it. *See `src/kubernetes/services/networking/cloudflared/`.*
3. **The entrance.** Traefik receives the request on an entrance reserved for
   the tunnel and looks for the route of `sig.news`.
4. **The route.** It exists because two parties agreed. The application's
   manifest asks for that hostname, `to: [internet]`. This repository grants
   it. *See `src/kubernetes/policy/applications.yaml`.*

Private tools take the other entrance. `grafana.internal.jterrazz.com` answers
only from the founder's private network, and the tunnel cannot reach it.

*The idea to keep: nothing is open by default, and every opening is written
down twice.* More in [Networking](../concepts/networking.md) and
[Connections](../concepts/connections.md).

## Journey two: a change reaches production

Grafana needs more memory.

```mermaid
flowchart LR
  edit["Edit one number"] --> pr["Pull request"]
  pr --> check["Check<br/>tests, then a rehearsal<br/>on a throwaway cluster"]
  check --> merge["Merge"]
  merge --> deploy["Deploy"]
  deploy --> verify["Verify<br/>the live platform"]
```

1. **The edit.** One line, in Grafana's folder. It passes as long as it fits the
   budget the platform gives that namespace.
2. **The check.** CI renders every unit and tests it. Because this change
   touches the platform, it also installs today's platform on a disposable
   cluster and upgrades it with the change.
3. **The deploy.** After the merge, the same pipeline runs one command on the
   machine. That command has no list of services: it reads the folders. *See
   `src/kubernetes/helmfile.yaml.gotmpl`.*
4. **The proof.** Tests question the live platform from the private network,
   then from the internet. Do the routes answer? Are the private ones really
   private? *See `specs/specs/`.*

An application makes the same journey from its own repository, without waiting
for this one.

*The idea to keep: a change is done when the live system has been questioned,
not when a job is green.* More in [Delivery](../concepts/delivery.md).

## Journey three: something breaks at night

The Signews API stops answering.

```mermaid
flowchart LR
  manifest["Its manifest says<br/>what healthy means"] --> record["Its Record,<br/>in the cluster"]
  record --> prober["studio-prober<br/>asks every minute"]
  prober --> grafana["Grafana<br/>one rule for all checks"]
  grafana --> relay["studio-alerts"] --> slack["One Slack message"]

  prober --> healthz["health.jterrazz.com"]
  healthz --> monitor["A monitor outside<br/>the machine"]
```

1. **The declaration.** The application said what healthy means in its own
   manifest. The chart published that in the cluster as a Record.
2. **The question.** The prober lists the Records and runs what it finds. A
   unit deployed yesterday is checked today; nobody registered it.
3. **The message.** After five minutes of failure, an alert leaves. It says who
   is affected and what to do first. The same message is edited until the end.
4. **The witness.** If the whole Mac had died, none of this would run. So a
   monitor outside asks `health.jterrazz.com` every three minutes, and writes
   by email if nobody answers.

*The idea to keep: a unit describes itself, and the rest follows.* More in
[Health](../concepts/health.md) and [Alerting](../concepts/alerting.md).

## Now open the repository

| Open | You find |
| --- | --- |
| `src/kubernetes/services/` | one folder per capability, then one per tool |
| `src/kubernetes/policy/` | what the platform grants |
| `src/kubernetes/charts/manifest/` | what turns a manifest into Kubernetes objects |
| `src/ansible/` | how the machine itself is configured |
| `specs/` | the questions asked of the live platform |
| `docs/decisions/` | why each choice was made |

Pick a tool, `src/kubernetes/services/workspace/kaneo/` for instance. Its
README says why it is here and what can go wrong. Its manifest says the rest.
