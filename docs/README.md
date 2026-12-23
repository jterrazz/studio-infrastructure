# Documentation

Four ways in. Pick the one that sounds like you.

## I am discovering it

Read in this order. No access needed.

1. [What runs here](start/what-runs-here.md): the products, the tools, and why each one.
2. [Try it](start/try-it.md): turn one file into a deployment, on your computer.
3. [How it works](concepts/architecture.md): a visitor, a change and a failure, end to end.
4. [Principles](concepts/principles.md): why one Mac, why Kubernetes, and ten rules.
5. [Stories](concepts/stories.md): what went wrong, and what it changed.

## Something is wrong

| What you see                         | Read                                                   |
| ------------------------------------ | ------------------------------------------------------ |
| Every site is down                   | [Everything is down](guides/everything-is-down.md)     |
| An alert arrived, or one thing fails | [Operate](guides/operate.md)                           |
| The usual way in is closed           | [Emergency access](guides/emergency-access.md)         |
| Data is lost or damaged              | [Back up and restore](guides/back-up-and-restore.md)   |
| A secret leaked, or must change      | [Rotate a credential](guides/rotate-a-credential.md)   |
| The machine must be rebuilt          | [Repave the cluster](guides/repave-the-cluster.md)     |

## I am changing it

| I want to…                              | Read                                                       |
| --------------------------------------- | ---------------------------------------------------------- |
| Make a first change                     | [Develop](guides/develop.md)                               |
| Prove it works                          | [Test](guides/test.md)                                     |
| Put it online                           | [Release](guides/release.md)                               |
| Add an application                      | [Add an application](guides/add-an-application.md)         |
| Build a good container image            | [Build an image](guides/build-an-image.md)                 |
| Add a tool                              | `src/kubernetes/services/README.md`, "Add a service"        |
| Be warned of a problem                  | [Add an alert](guides/add-an-alert.md)                     |
| Change an address                       | [Rename a host](guides/rename-a-host.md)                   |
| Upgrade PostgreSQL                      | [Upgrade a datastore](guides/upgrade-a-datastore.md)       |
| Move something everything depends on    | [Run a migration window](guides/run-a-migration-window.md) |
| Write a page like these                 | [Write docs](guides/write-docs.md)                         |

## I want to understand one subject

[Security](concepts/security.md) ·
[Data](concepts/data.md) ·
[Words](reference/words.md) ·
[What lives outside this repository](reference/outside.md)

Each folder of `src/` also explains itself in its own README. The one you will open most is
`src/kubernetes/charts/manifest/`: every key of the file that describes a unit.

## Why it is built this way

Every important choice has a [decision record](decisions/), written the day it was made.
Seven explain most of the rest:

1. [One virtual machine is the only target](decisions/004-one-orbstack-vm-is-the-only-target.md)
2. [Visitors come in through a tunnel](decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)
3. [One file describes one unit](decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)
4. [Two units talk only if both agree](decisions/034-a-flow-exists-when-both-sides-consent.md)
5. [Applications deploy with no stored password](decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)
6. [Every volume is exported every night](decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)
7. [A unit says what healthy means](decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)

Three read like detective stories: [the disk that charged by the flush](decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md),
[the memory bug that looked like a database](decisions/013-grafana-gets-768mi-and-configmap-only-reach.md) and
[the resolver that refused us](decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md).

Records 010, 023, 025, 029 and 032 were replaced. Records 050 and 051 are still proposals.
