# Architecture

How it all fits, in three journeys: a visitor's request, a change, and a failure that becomes a message. Then what exists
around this repository, and the limits to know.

## The picture

```mermaid
flowchart TB
  visitor(["Visitors"]) --> edge["Cloudflare edge"]
  people(["Founder, agents, CI"]) --> tailnet["Tailnet"]

  subgraph mac["The cluster Mac"]
    subgraph node["The node: a Debian VM in OrbStack"]
      subgraph k3s["k3s"]
        tunnel["cloudflared"] --> traefik["Traefik"]
        traefik --> services["Services"]
        traefik --> applications["Applications"]
      end
    end
    disk[("Volumes and backups")]
  end

  edge -- "tunnel dialled from inside" --- tunnel
  tailnet -- "private HTTPS" --> traefik
  tailnet --> api["k3s API and ssh"]
  services --- disk
  applications --- disk
```

Nothing listens on a public address. The data is on the Mac, outside the virtual machine, so the machine can be destroyed and
rebuilt around it.

**A few words are enough to read everything else:**

| Word | Means here |
| --- | --- |
| **unit** | one folder, one `manifest.yaml`, one identity: a service, an application or the host |
| **service** | someone else's tool, described in this repository |
| **application** | the founder's code, described in its own repository |
| **platform** | the machine and its services |
| **estate** | the platform and the applications |
| **capability** | what a tool brings, and the folder it is filed under |
| **node** | the machine that runs k3s |
| **the Host** | the unit for what no single tool owns. A lowercase host is a domain name |
| **tailnet** | the founder's private network, on Tailscale |
| **Record** | what a unit publishes about itself in the cluster |
| **repave** | delete the machine and rebuild it, data kept |

## A visitor opens sig.news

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

1. **The name** leads to Cloudflare. Nobody typed that DNS record: `external-dns` wrote it when the route appeared.
2. **The tunnel** was opened from inside, by a pod. The machine has no public address.
3. **The route** exists because two parties agreed. The application's manifest asks for the hostname, and
   `src/kubernetes/policy/applications.yaml` grants it.

A private tool such as Grafana takes the other entrance, which only the tailnet reaches and the tunnel cannot.

## A change reaches production

There are two roads. The platform is deployed by this repository when `main` changes. An application is deployed by its own
repository, with a chart published from here. So the platform changes a service without asking seven repositories, and an
application ships ten times a day without a commit here.

```mermaid
flowchart LR
  subgraph here["This repository"]
    pr["Pull request"] --> check["Check<br/>tests, then a rehearsal<br/>on a throwaway cluster"]
    check --> deploy["Merge<br/>deploys the platform"]
    deploy --> verify["Verify<br/>questions the live platform"]
    deploy --> chart["Publish<br/>the chart"]
  end

  subgraph app["An application's repository"]
    push["Push or tag"] --> render["Render with<br/>the pinned chart"]
    render --> own["Deploy, as its<br/>GitHub identity"]
  end

  chart -. "a version it chooses" .-> render
```

- **The deploy has no list of services.** It reads the folders.
- **An application holds no key to the cluster.** Its job proves which repository it is, and admission judges each object it
  writes ([Security](security.md#deploying-without-a-stored-credential)).
- **A chart version is written once**, and applications pin it with its digest. A chart change therefore breaks an application, if at
  all, in its own pull request.

## Something breaks at night

```mermaid
flowchart LR
  manifest["Its manifest says<br/>what healthy means"] --> record["Its Record,<br/>in the cluster"]
  record --> prober["studio-prober<br/>asks every minute"]
  prober --> grafana["Grafana<br/>one rule for all checks"]
  grafana --> relay["studio-alerts"] --> slack["One Slack message"]

  prober --> healthz["health.jterrazz.com"]
  healthz --> monitor["A monitor outside<br/>the machine"]
```

1. **The unit declared** what healthy means. The chart published it as a Record.
2. **The prober** lists the Records and runs what it finds. A unit deployed yesterday is checked today; nobody registered it.
3. **One message** leaves after five minutes of failure. It says who is affected and what to do first, and is edited until the end.
4. **If the whole Mac died**, none of this would run. A monitor outside asks every three minutes, and writes by email.

## The repositories around this one

| Repository | Its one job | What links it here |
| --- | --- | --- |
| [studio-actions](https://github.com/jterrazz/studio-actions) | the pipelines every application calls | pins the version and digest of the chart |
| `studio-prober` | runs every health check | lists the Records |
| [studio-alerts](https://github.com/jterrazz/studio-alerts) | turns an alert into one Slack message | receives Grafana's webhook |
| `studio-os` | shows the estate to the founder | lists the Records, reads the metrics |
| `studio-ci` | starts disposable runners for private repositories | none: it runs on the agents' Mac |

The products are `signews-api`, `signews-web`, `jterrazz-web` and `spwn-web`.

## The limits to know

- **When the Mac stops, everything stops**, including what would report it. Only the outside monitor can tell.
- **The volumes and their backups share one disk.** An offsite copy is still made by hand
  ([Data](data.md#what-can-go-wrong)).
- **One key opens every backup**, and exists in one place ([Security](security.md#the-one-that-cannot-be-replaced)).
