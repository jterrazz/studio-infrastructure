# Stories

Eight incidents and surprises, told with their real cause. Seven were explained. All of them changed
something you can still find in this repository.

## One alert in three never arrived

From 25 November 2026, about a third of the alerts failed to reach Slack. From the machine itself,
Slack's address resolved every time, so nothing looked broken.

The day before, a public DNS service, Quad9, had begun to refuse our network. The machine quietly
switched to another one. The cluster's own resolver did not: it took a refusal for an answer, passed
it on to the programs, and kept sending Quad9 its share of the questions.

It lasted three weeks. The cluster now has its own list of resolvers, and a test asks each of them for
names nobody has looked up before.
[The decision](../decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md).

## The database that was not guilty

Grafana kept freezing. Its log complained about its database, SQLite, so in July 2026 we blamed a
lock in SQLite.

In September, we measured inside a freeze. The kernel was using 98% of the processor time, and
Grafana almost none. Its memory limit was too low: it left no room to keep the database file in
memory, so the kernel threw pages away and read them back, millions of times.

The limit went from 384 to 768 MB. The error message had been true. It was a consequence, not the
cause. [The decision](../decisions/013-grafana-gets-768mi-and-configmap-only-reach.md).

## The machine that could not say it was down

On 15 December 2026, a drop in voltage stopped the Mac for 22 minutes. No alert came. The checks,
the alert engine and the program that writes to Slack were all on the machine that had stopped.

No better rule inside the machine could have helped. So a small public page now gives one answer,
well or not, and a monitor hosted elsewhere reads it every few minutes. When nothing answers, that
silence is the alert. It is sent by email as well as Slack, in case Slack is the problem.
[The decision](../decisions/044-only-actionable-service-failures-notify.md).

## Two minutes with no public site

On 25 October 2026, we gave the DNS records of the public sites to a tool, external-dns. At its first
start, it deleted all of them. The sites were gone for about two minutes, until the records were
created again by hand.

The tool did what we had asked: keep DNS identical to the routes it sees. But its new version looked
for a label under a new name. It saw no route at all, and concluded that no record should exist.

It may now create and update, never delete. The price is an old record to remove by hand now and
then. [The decision](../decisions/026-a-public-route-is-published-by-its-ingressroute.md).

## The disk that charged by the flush

A program that saves 15 MB a day could write tens of gigabytes a day to the Mac's disk. The size of the data
was not the problem.

Each time a program says "make sure this is really on disk", the virtual machine takes it literally,
and the Mac does the full work. That costs about 135 KB, even for one line. A store that asks every
five seconds pays all day long.

So each store was tuned to ask less often: every minute for metrics and logs. A crash can lose that
minute of measures, which we accept. A product's own database is not on that list.
[The decision](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md).

## Fourteen gigabytes for ten images

In September 2026, the image registry held 796 versions for 10 names, and 14 GB. Each new image took
the name of the last one, and the old one stayed, nameless.

That registry deletes nothing by itself. The cleaning job it needed came with four workarounds,
including an alert for the day the job itself would stop.

We replaced the registry rather than the job. Zot cleans up on its own, every six hours. After the
move, the same images took 1.2 GB. The four workarounds were deleted too.
[The decision](../decisions/014-the-registry-collects-its-own-garbage.md).

## When everything was critical

Before 16 December 2026, 44 checks out of 69 were marked critical. With so many, the word no longer
helped anyone decide what to look at first.

Each check then had to answer one question: what does the founder do on reading it? Critical now
means that someone outside is being harmed, or that a loss nobody can undo is close. An internal tool that is
down can wait until morning. A fact that asks for nothing is a graph.

On the platform today, one check and three rules are critical, few enough to be believed.
[The decision](../decisions/044-only-actionable-service-failures-notify.md).

## The cut nobody explained

On the night of 17 December 2026, twenty service namespaces and eight applications moved in one
planned window. No data was lost. The planned cut lasted four and a half minutes.

Fifty-one minutes after it began, the public sites went down again, for five to six minutes. We never
found out why. The tunnel had been recreated twice, but after the first error, so that explains nothing.

We changed the order anyway: the way in now moves first, and then nobody touches it. It is a
precaution, not an explanation. [How such a window is run today](../guides/run-a-migration-window.md).

## Next

- [Principles](principles.md): the rules these stories left behind.
- [Operate](../guides/operate.md): what to do when it is your turn.
