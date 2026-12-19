# Run a migration window

How to move something every unit depends on (namespaces, paths, the names
grammar) in one planned cut, and the order that keeps the public sites up
while it happens. Written from the namespace window of 2026-12-17, which
took the public estate down twice.

> **For:** whoever leads a change that no single deploy can carry.
> **Before:** [Principles](../concepts/principles.md), [Names](../concepts/names.md), [Back up and restore](back-up-and-restore.md).
> **Next:** [Release](release.md), [Repave the cluster](repave-the-cluster.md).

## When to use this

A change renames or moves what the catalog, the network policies and the
volumes all name at once. A chart version carries the whole catalog, so one
unit cannot move alone: the estate moves in one tree and one chart version.
Downtime is an accepted price. Lost data is not.

An ordinary chart or service change is [Release](release.md), not this.

## 1. Before the window

1. **Rehearse on a throwaway cluster**, from the live tree to the new one,
   until the run needs no decision ([Test](test.md)).
2. **Export, then restore the export.** A night's export that passed the
   drill is the only rollback for data
   ([Back up and restore](back-up-and-restore.md)).
3. **Record the fleet** with `make redeploy-apps`, and count rows and files
   per volume to compare afterwards.
4. **Freeze deploys** in every repository. One writer during the window.
5. **Silence Grafana for the units that move**, with an end time
   ([Respond to an alert](respond-to-an-alert.md#silence-only-with-an-end)).
   Leave the external monitors alone: they have no maintenance window, and
   their incidents are the measure of the cut.
6. **Start a probe** on each public site and on one private route, once a
   few seconds, logging the time and the status. Keep it running to the end.

## 2. Move the way in first

The tunnel and Traefik carry every other unit's traffic. They move first
and stay up for everything that follows.

1. Create their new namespaces, policies and Secrets, and wait for the
   Secrets to sync.
2. Start the new cloudflared beside the old one. A tunnel serves through
   every connector that holds its token, so the two overlap.
3. Keep the old path until all three hold: Traefik has ready endpoints, the
   new connector logs its edge connections, and both probes answer.
4. Only then stop the old connector.

Keep Traefik and the new connector available through every later step.

## 3. Move the rest, one unit at a time

Rehearse the migration order first, for example operators, telemetry, the registry,
the tools, then the applications. For each unit, stop the old release,
reattach its retained volume, install the new one, and wait for it to be
ready before the next. Each tool is down for its own swap alone.

- A volume is reattached, never recreated: same directory, same inodes.
- Old namespaces stay, scaled to zero, until the proof below. They are the
  rollback.
- Tokens bound to the old ServiceAccount need replacing. Mint the MCP clients' tokens in
  the new namespace inside the window
  ([Rotate a credential](rotate-a-credential.md)).

## 4. Stop on a public error

On a 530, a 502, or the loss of either probe: pause. Restore the last
working path before anything else, then find the cause. A window that
continues through a public outage adds a second fault to the first.

## Prove it

- `make test VANTAGE=auto` passes with `VANTAGE=internet`, `VANTAGE=tailnet` and `VANTAGE=node`.
- Every volume is bound, with the counts of step 1.3 equal or higher.
- The export of the new state restores.
- The probe log shows each cut and its length. Write them in the pull
  request.

Only then delete the old namespaces and lift the freeze.

## What the 2026-12-17 window taught

Twenty service namespaces and eight applications moved, with no data lost.
The public estate was cut twice, times in UTC.

| When | What | Length |
| --- | --- | --- |
| 23:03:43 | the planned switch: every public site | 4 min 31 s |
| 23:54:31 | unplanned: 530 on three public sites, then 502 on the API | 5 to 6 min |

- **The second cut started before the first recorded sandbox restart.**
  Kubernetes recreated cloudflared's sandbox at 23:55:40 and 23:58:56.
  The timing alone cannot establish what caused the initial 530.
- **The health endpoint was out for 6 min 58 s**, 57 s of it a Helm
  rollback after a field-management conflict.
- **The external monitor reported each cut within three minutes** and
  resolved each by itself. Its resolution time is when it noticed, not how
  long the cut lasted: measure with the probe.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Every public site answers 530 | check whether any connector has an edge connection | if none do, restore the previous cloudflared and read `kubectl logs -n networking-cloudflared deploy/cloudflared` |
| Public sites answer 502 or 404 | the tunnel is up, Traefik's `tunnel` entrypoint has no endpoint or no route | check Traefik's endpoints and the network policy that admits cloudflared |
| A pod is stuck on a volume | the volume still names its old claim | reattach it from the recorded fleet, never delete it |
| A Helm upgrade fails on a field conflict | an earlier manager owns the field | roll back that release alone; fix the ownership before the next try |
| Counts differ after the move | a writer was live during the swap | keep both states, stop the unit, and let the founder arbitrate; never restore an old export over it |
