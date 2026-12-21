# Run a migration window

How to move something every unit depends on, such as namespaces, paths or the names
grammar, in one planned cut. Data is never at risk, and the public sites stay up as long
as possible.

> Before: [Back up and restore](back-up-and-restore.md). An ordinary change to a service
> or to the chart is [a release](release.md), not a window.

Such a change cannot be spread out: one chart version names every service at once, so
the estate moves together. Downtime is an accepted price. Lost data is not.

## 1. Before the window

1. **Rehearse on a throwaway cluster**, from today's tree to the new one, until no step
   needs a decision.
2. **Export, and prove that the export restores.** It is the only way back for data.
3. **Record the fleet** ([how](repave-the-cluster.md#1-record-the-fleet)), and count the
   rows and files of each volume.
4. **Freeze deploys** in every repository. One person or agent writes during the window.
5. **Silence Grafana** for the units that move,
   [with an end time](respond-to-an-alert.md#silence-only-with-an-end). Leave Better
   Stack alone: its incidents measure the cut.
6. **Start a probe** that asks each public site and one private route every few seconds,
   and logs the time and the status. Keep it running to the end.

## 2. Move the way in first

The tunnel and Traefik carry everyone else's traffic. Move them first, then do not touch
them again.

1. Create their new namespaces, policies and Secrets. Wait for the Secrets to sync.
2. Start the new `cloudflared` **beside** the old one. Both can serve one tunnel.
3. Wait until Traefik has ready endpoints, the new connector logs its connections, and
   both probes answer.
4. Only then stop the old connector.

## 3. Move the rest, one unit at a time

Use the order you rehearsed: for example operators, telemetry, the registry, the tools,
then the applications. For each unit:

1. Stop the old release.
2. Reattach its volume: same directory, never a new one.
3. Install the new release, and wait until it is ready.

Keep the old namespaces, scaled to zero, until the proof. They are the way back.

A renamed namespace invalidates the tokens bound to it. Mint the MCP clients' tokens
again during the window ([Rotate a credential](rotate-a-credential.md)).

## 4. Stop on a public error

On a 530, a 502 or a silent probe: **pause, restore the last path that worked, then look
for the cause.** Continuing adds a second fault to the first.

## Prove it

- `make test` passes with `VANTAGE=internet`, `VANTAGE=tailnet` and `VANTAGE=node`.
- Every volume is bound, with counts equal to or above those of step 1.
- An export of the new state restores.
- The probe's log gives each cut and its length. Write them in the pull request.

Then delete the old namespaces and lift the freeze.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Every public site answers 530 | no connector is linked to Cloudflare | restore the old `cloudflared`, then read the new one's log |
| Public sites answer 502 or 404 | the tunnel works, but Traefik has no endpoint or route | check its endpoints and the policy that admits `cloudflared` |
| A pod waits for its volume | the volume still names its old claim | reattach it. Never delete it |
| Helm refuses a field | another owner wrote it | roll back that release alone, and fix the ownership |
| Counts differ | something wrote during the move | stop the unit, keep both states, and let the founder decide. Never restore an old export over it |

## What the window of 17 December 2026 taught

Twenty service namespaces and eight applications moved, without losing data. The public
sites were cut twice (UTC).

| When | What | Length |
| --- | --- | --- |
| 23:03 | the planned switch | 4 min 31 s |
| 23:54 | unplanned: 530 on three sites, then 502 on the API | 5 to 6 min |

- **The second cut was never explained.** `cloudflared` was recreated twice, but after
  the first error. This is why the way in now moves first and is then left alone.
- **The public verdict was down for 6 min 58 s**, of which 57 seconds for a rollback
  after a field conflict.
- **Better Stack reported each cut within three minutes.** Its times say when it noticed,
  not how long the cut lasted. Measure with the probe.
