# ADR-019: OpenPanel's datastores run supported versions above upstream's pins

**Status:** Accepted
**Date:** 2026-10-24

## Context

OpenPanel, the analytics tool, documents only the database versions of its own
compose file: `postgres:14-alpine`, `redis:7.2.5-alpine` and, for the 2.3.0
images, ClickHouse 26.1.3.52. Those versions age. PostgreSQL 14 reaches its end of
life on 2026-11-12. ClickHouse 26.1 is not a long-term release: it left support in
May 2026 and carries CVE-2026-51992, an SQL injection through `CREATE DICTIONARY`,
fixed after 26.3.9.8.

Keeping upstream's versions means running unsupported software. Taking the newest
means trusting a compatibility nobody states.

## Decision

Each store runs the newest line that a support statement or a test on the live
data covers, and no further.

- **ClickHouse: the 26.3 LTS line, never past 26.4.**
  - 26.5 changes `date_time_input_format` to `best_effort`, and with it how events
    are parsed. 26.7 rejects the AggregatingMergeTree shape OpenPanel's
    materialized views use.
  - The move, on 2026-10-24, followed a boot of 26.3.60.2 on a copy of the live
    data: all 29 tables and 6 materialized views loaded, row counts matched, no
    server error. The 26.1 copy kept for rollback was deleted on 2026-10-25, after
    a day of clean ingestion.
  - A patch within 26.3 is free. A minor repeats that test.
- **PostgreSQL: `18-alpine`, pinned by digest.**
  - The only statement above 14 is Prisma 6's list of supported databases (9.6 to
    18): the ORM's, not the application's.
  - It moved from 14 to 17 on 2026-09-19 and from 17 to 18 on 2026-12-16, each
    time by a verified dump and restore
    ([Upgrade a datastore](../guides/upgrade-a-datastore.md)). Never swap the
    image: 18 moved the default data layout.
  - The digest is the one the cluster runs, so a restart never changes the engine
    under its data.
- **Redis: the latest 7.x, not 8.**
  - Neither OpenPanel nor BullMQ, its job queue, states support for Redis 8. That
    would be two assumptions with no source under the queue.
  - 7.4 is a minor of the line upstream pins, verified to start with this user
    (999:1000) and these arguments. 7.2 cannot read its files, so there is no way
    back, which is acceptable for a queue that can be rebuilt.

The rest follows upstream too:

- **ClickHouse runs upstream's self-hosting config verbatim**: logs to the
  console, no heavy system log tables. That is also the fix for upstream issue
  #324, where ClickHouse sat at about 140% CPU once logrotate broke its file
  handle.
- **ClickHouse and Redis hold no credential.** Each store is reachable only from
  its unit's pods and dials nothing but DNS. The unit's `connections` are the only
  thing in front of a database without a password.

## Consequences

- Every store is within its own support window, on versions OpenPanel never
  tested. The boot test on live data and the kept rollback copy stand in for that.
- A ClickHouse minor, or any move past 26.4, needs a new test on a copy of the
  data before approval.
- The former update rules held ClickHouse to 26.3 and Redis below 8, and left
  PostgreSQL out. For a PostgreSQL major, follow the
  [datastore procedure](../guides/upgrade-a-datastore.md).

## Revisions

Revised 2026-12-16: PostgreSQL is 18, pinned by digest, after a verified dump and restore; the stores are fenced by their unit's `connections`.

Revised 2026-12-17. Reviewers now enforce the datastore version limits by hand.

Written 2026-10-24 from the comments in `src/kubernetes/services/openpanel/`
(commit 9f49d38 for ClickHouse; the PostgreSQL move of 2026-09-19) that this
record replaces.
