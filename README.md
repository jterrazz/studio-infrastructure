<h1 align="center">
  <img src="docs/_assets/logo.svg" width="72" height="72" alt=""><br>
  Studio Infrastructure
</h1>

<p align="center"><strong>Everything a one-person studio runs, on one Mac mini.</strong></p>

<p align="center">
  <a href="docs/start/what-runs-here.md">What runs here</a> ·
  <a href="docs/concepts/architecture.md">How it works</a> ·
  <a href="#try-it">Try it</a> ·
  <a href="docs/concepts/stories.md">Stories</a> ·
  <a href="docs/README.md">Docs</a>
</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/_assets/hero-dark.webp"><img src="docs/_assets/hero-light.webp" width="100%" alt="On the left, a manifest of about twenty lines. On the right, what the platform adds: an address, a DNS record, a secret, a closed network, a disk, a nightly backup and a health check"></picture>
</p>

One founder runs several small public products, and the tools they and their AI
agents work with. All of it lives on one machine, described in this repository.

**An application says what it is in one file. The platform gives it an address,
its secrets, a closed network, backups and alerts.**

## Why it exists

A studio of one has no operations team. Nobody is on call but the founder, and
AI agents do much of the work. What only lives in somebody's memory is lost by the
next session.

So the rule here is simple: **one person can understand it, and an agent can operate
it without asking that person to remember.** Every choice follows from that.
[Read the principles →](docs/concepts/principles.md)

## What you get

<p align="center">
  <a href="docs/guides/release.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/_assets/ship-dark.webp"><img src="docs/_assets/ship-light.webp" width="410" alt="Rehearsed before it ships: a change is checked, rehearsed on a throwaway cluster, deployed, then the live platform is tested again"></picture></a>
  <a href="docs/guides/operate.md"><picture><source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/_assets/alert-still-dark.webp"><source media="(prefers-reduced-motion: reduce)" srcset="docs/_assets/alert-still-light.webp"><source media="(prefers-color-scheme: dark)" srcset="docs/_assets/alert-dark.webp"><img src="docs/_assets/alert-light.webp" width="410" alt="One message per problem: a red Slack message says what fails and what to do first, then the same message turns green when it is over"></picture></a>
  <a href="docs/concepts/security.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/_assets/consent-dark.webp"><img src="docs/_assets/consent-light.webp" width="410" alt="Closed by default: two units can talk only when the manifest of each one names the other"></picture></a>
  <a href="docs/concepts/data.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/_assets/backup-dark.webp"><img src="docs/_assets/backup-light.webp" width="410" alt="Backups that are proved: every night is saved, and every Wednesday one is restored into a throwaway database"></picture></a>
</p>

- **Each application ships by itself**, from its own repository, with no key to the
  cluster stored anywhere.
- **No door on the internet.** The machine calls out to Cloudflare. Nothing calls in.
- **Data outlives the cluster.** Destroy the virtual machine and rebuild it: the data
  stayed on the Mac.
- **An alert asks for something.** If there is nothing to do, there is no message.

**What you do not get: a second machine.** When the Mac stops, everything stops. A few
minutes of outage are acceptable here. A lost row is not.

<sub>Pictures use an invented application.</sub>

## How it works

```text
 Visitors             Founder, CI
     │                     │
 Cloudflare         private network
     │ tunnel              │
 ┌───┴─────────────────────┴───┐
 │ One Mac mini                │
 │                             │
 │  Traefik, the door          │
 │   ├─ products               │
 │   └─ tools                  │
 │         │                   │
 │  data, on the Mac's disk    │
 └─────────────────────────────┘
```

The products and the tools run in k3s, a small Kubernetes, inside a Linux virtual
machine. [Follow a visitor, a change and a failure →](docs/concepts/architecture.md)

## Try it

You do not need the machine to see what the platform makes of a file. With Git and
[Helm](https://helm.sh):

```sh
git clone https://github.com/jterrazz/studio-infrastructure.git
cd studio-infrastructure
```

[Try it](docs/start/try-it.md) then takes the manifest of the picture above and shows
the ten Kubernetes objects it becomes, on your own computer.

## Find your way

| You want to                       | Read                                                          |
| --------------------------------- | ------------------------------------------------------------- |
| Know what runs here, and why      | [What runs here](docs/start/what-runs-here.md)                |
| Put an application on it          | [Add an application](docs/guides/add-an-application.md)       |
| Add a tool                        | [Services](src/kubernetes/services/README.md#add-a-service)   |
| Change the platform               | [Develop](docs/guides/develop.md)                             |
| Fix something, now                | [Everything is down](docs/guides/everything-is-down.md), or [Operate](docs/guides/operate.md) |
| Understand a choice               | [The decisions that matter](docs/README.md#why-it-is-built-this-way) |

## What is in this repository

| Folder                                                                 | What it holds                                         |
| ---------------------------------------------------------------------- | ----------------------------------------------------- |
| [`src/ansible/`](src/ansible/README.md)                                | The machine: from a bare Mac to a running cluster     |
| [`src/kubernetes/`](src/kubernetes/README.md)                          | What runs on it                                       |
| [`src/kubernetes/charts/manifest/`](src/kubernetes/charts/manifest/README.md) | The engine that turns one file into all the rest |
| [`src/kubernetes/policy/`](src/kubernetes/policy/README.md)            | Who may do what                                       |
| [`src/kubernetes/services/`](src/kubernetes/services/README.md)        | The tools, one folder each                            |
| `specs/`                                                               | Tests that run against the live platform              |
| `tools/`                                                               | The scripts behind `make`                             |

Merging a change that touches the platform deploys it. A change to these pages does not.
