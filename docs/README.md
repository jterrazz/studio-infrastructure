# What crosses the repository

The explanation of a folder is in that folder. This one holds only what belongs to none: the reasons,
the system as a whole, and the procedures that touch several parts at once.

**A page exists only if a reader would act wrongly without it**, and nothing else can say it: no code, no schema,
no comment, no `make` view.

## Understand

| Page | Answers |
| --- | --- |
| [Architecture](concepts/architecture.md) | how it all fits: a request, a change and a failure, end to end |
| [Principles](concepts/principles.md) | the situation that forced these choices, and the ten rules that follow |
| [Security](concepts/security.md) | what keeps whom out, where secrets are, and what is not covered |
| [Data](concepts/data.md) | where the bytes are, what survives, what may be lost |

## Change

| Page | To |
| --- | --- |
| [Develop](guides/develop.md) | change this repository, and know where a fact goes |
| [Test](guides/test.md) | prove a change, and know what nothing proves |
| [Release](guides/release.md) | follow a merge to production |
| [Add an application](guides/add-an-application.md) | put the founder's code on the platform |
| [Add an alert](guides/add-an-alert.md) | declare a check, or write a rule |
| [Rename a host](guides/rename-a-host.md) | move a hostname without breaking its clients |
| [Run a migration window](guides/run-a-migration-window.md) | move something every unit depends on |

## Repair

| Page | When |
| --- | --- |
| [Operate](guides/operate.md) | an alert arrived, or something is broken |
| [Emergency access](guides/emergency-access.md) | the normal way in is gone |
| [Back up and restore](guides/back-up-and-restore.md) | data is lost, or a risky change is coming |
| [Rotate a credential](guides/rotate-a-credential.md) | a secret must change, or leaked |
| [Upgrade a datastore](guides/upgrade-a-datastore.md) | PostgreSQL changes major version |
| [Repave the cluster](guides/repave-the-cluster.md) | the machine must be rebuilt |

## Look up

| Page | Holds |
| --- | --- |
| [Outside the repository](reference/outside.md) | what is set in vendors' consoles, and no code can rebuild |
| [Decisions](decisions/) | why each choice was made, on the day it was made |
