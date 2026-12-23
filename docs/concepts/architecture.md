# How it works

One Mac mini, one Linux virtual machine, one small Kubernetes called k3s. Here it is in three
journeys: a visitor opens a page, a change reaches production, and something breaks at night.

## The whole picture

```text
 Visitors               You, CI
     │                     │
 Cloudflare         private network
     │ tunnel              │
 ┌───┴─────────────────────┴───┐
 │ Mac mini                    │
 │ ┌─────────────────────────┐ │
 │ │ Linux VM, k3s           │ │
 │ │  Traefik ─► products    │ │
 │ │          └► tools       │ │
 │ └────────────┬────────────┘ │
 │       data and backups      │
 └─────────────────────────────┘
```

The data sits on the Mac, outside the virtual machine. So the machine can be deleted and rebuilt
around it.

Six words are enough for the rest. [All the others are here](../reference/words.md).

- **Unit**: one thing that is described and watched, with its own `manifest.yaml`.
- **Service**: a unit made of someone else's software, such as Grafana. It is described here.
- **Application**: a unit made of the studio's own code. It is described in its own repository.
- **Platform**: the machine and its services.
- **Tailnet**: the private network, on Tailscale.
- **Record**: what a unit publishes about itself in the cluster.

## A visitor opens sig.news

```text
 browser
    │  https://sig.news
 Cloudflare
    │  a tunnel, opened from inside
 cloudflared
    │  the public entrance
 Traefik
    │  the route for sig.news
 signews-web
```

1. **The name leads to Cloudflare.** Nobody typed that DNS record. `external-dns` wrote it when
   the route appeared.
2. **The request comes down a tunnel.** `cloudflared` opened it from inside, so the machine needs
   no public address.
3. **Traefik finds the route.** It exists because two sides agreed: the application asked for the
   name, and [this repository granted it](../../src/kubernetes/policy/README.md).

A private tool such as Grafana uses another entrance, which only the tailnet reaches. The tunnel
cannot get there, so a private page cannot become public through a wrong name.

## A change reaches production

There are two roads, so that neither waits for the other.

```text
 The platform         An application
 this repository      its own repository
      │                     │
 tests + rehearsal    its own tests
      │                     │
 merge to main        push, or a version
      │                     │
 deploy               deploy, with the
      │               chart it chose
 publish the chart
      │
 test the live result
```

**The platform.** On a pull request, the tests run while the deploy is rehearsed on a throwaway
cluster. After the merge, both run again. Then the platform is deployed, and the live result is
tested, from the internet and from the private network. The deploy installs every folder it finds under
`services/`, so there is no list to keep up to date.

**An application.** It ships whenever it wants, with no commit here. It stores no key to the
cluster: GitHub vouches for the job, and the cluster checks each object it writes
([Security](security.md#deploying-without-a-stored-credential)).

**The chart** joins the two roads. It is the template that turns a manifest into Kubernetes
objects. Each application picks its version, so a new one can only break an application in that
application's own pull request.

[Follow a release, step by step](../guides/release.md).

## Something breaks at night

```text
 manifest       "healthy means /health
    │            answers"
 Record
    │
 studio-prober  asks every minute
    │
    ├► Grafana ─► studio-alerts ─► Slack
    │
    └► health.jterrazz.com
               ▲
        a monitor outside asks
```

1. **The unit said what healthy means.** The chart published it as a Record.
2. **The prober reads the Records and asks.** A unit deployed yesterday is checked today. Nobody
   had to register it.
3. **One Slack message arrives after about seven minutes.** Five of them confirm that it is not a
   passing hiccup. The message says who is affected and what to do first, and it is updated until
   the end.
4. **If the whole Mac is dead, none of this runs.** So a monitor elsewhere asks every three
   minutes, and writes to Slack and by email.

[How alerts are sorted](../../src/kubernetes/services/telemetry/README.md#alerts).

## The repositories around this one

| Repository                                                    | Its job                                         | Its link with this one                    |
| ------------------------------------------------------------- | ----------------------------------------------- | ----------------------------------------- |
| [studio-actions](https://github.com/jterrazz/studio-actions)  | The pipelines every application calls           | Pins the version of the chart             |
| [studio-alerts](https://github.com/jterrazz/studio-alerts)    | Turns an alert into one Slack message           | Receives Grafana's alerts                 |
| `studio-prober`                                               | Runs every health check                         | Reads the Records                         |
| `studio-os`                                                   | Shows you everything                            | Reads the Records and the metrics         |
| `studio-ci`                                                   | Starts a fresh runner for each private build    | Sends its figures, which can raise alerts |

The products have their own too: `signews-api`, `signews-web`, `jterrazz-web` and `spwn-web`. The
names without a link are private.

## The limits to know

- **When the Mac stops, everything stops.** Only the outside monitor can tell.
- **Live data and its backups are on one site.** There is no automatic offsite copy yet
  ([Data](data.md)).

## Next

- [Principles](principles.md): why it has this shape.
- [Stories](stories.md): the nights that shaped it.
