# Run a migration window

Move something every unit depends on, such as namespaces or paths, in one planned cut. Data is
never at risk, and the public sites stay up as long as possible.

Why one cut? A single chart version names every service, so they move together. A short outage is
an accepted price. Lost data is not.

```text
 rehearse, export, freeze
          │
 move the way in
          │
 move the rest, one by one
          │
 prove, then delete the old
```

## 1. Before the window

1. **Rehearse on a throwaway cluster**, from today's version to the new one, until no step needs a
   decision.
2. **Export, and [prove that the export restores](back-up-and-restore.md#2-prove-a-night-restores).**
   It is the only way back for data.
3. **[Record every application](repave-the-cluster.md#1-record-the-fleet)** and its exact release.
   Count the rows and files of each volume.
4. **Freeze deploys** in every repository. One person or agent writes during the window.
5. **Silence Grafana** for the units that move,
   [with an end time](operate.md#silence-only-with-an-end). Leave the outside monitor alone: it tells
   you what visitors see.
6. **Start a probe.** Every few seconds, it asks each public site and one private address, and logs
   the time and the answer. The monitor says when it noticed a cut. Only the probe says how long the
   cut lasted.

## 2. Move the way in first

`cloudflared` holds the tunnel, and Traefik sends each request to its unit. Everyone else's traffic
passes through them. Move them first, then do not touch them again. This order comes from
[a cut that nobody ever explained](../concepts/stories.md#the-cut-nobody-explained).

1. Create their new namespaces, network rules and secrets. Wait for the secrets to arrive.
2. Start the new `cloudflared` **beside** the old one. Both can serve one tunnel.
3. Wait until Traefik has ready endpoints, the new `cloudflared` logs its connections, and the probe
   gets answers.
4. Only then, stop the old one.

## 3. Move the rest, one unit at a time

Follow the order you rehearsed. For example: operators, telemetry, the registry, the tools, then the
applications. For each unit:

1. Stop the old release.
2. Attach its volume again: **the same directory, never a new one**.
3. Install the new release, and wait until it is ready.

Keep the old namespaces, scaled to zero, until everything is proved. They are the way back.

A token made in a namespace dies with its old name. Make the MCP clients' tokens again during the
window ([Rotate a credential](rotate-a-credential.md)).

## 4. Stop on a public error

On a 530, a 502 or no answer: **pause, put back the last path that worked, then look for the cause.**
Going on adds a second fault to the first.

## 5. Prove it, then clean up

- `make test` passes with `VANTAGE=internet`, `VANTAGE=tailnet` and `VANTAGE=node`.
- Every volume is attached, with counts equal to those of step 1, or above.
- An export of the new state restores.
- The probe's log gives each cut and its length. Write them in the pull request.

Then delete the old namespaces and lift the freeze.

## If it goes wrong

| What you see | Why | Do this |
| --- | --- | --- |
| Every public site answers 530 | no `cloudflared` is linked to Cloudflare | put the old one back, then read the new one's log |
| Public sites answer 502 or 404 | the tunnel works, but Traefik has no endpoint or route | check its endpoints, and the network rule that admits `cloudflared` |
| A pod waits for its volume | the volume still names its old claim | attach it again. Never delete it |
| Helm refuses a field | something else wrote it | roll back that release alone, and settle who owns the field |
| Counts differ | something wrote during the move | stop the unit, keep both states, and let the maintainer decide. Never restore an old export over it |

## Next

- [Stories](../concepts/stories.md): the window that taught us to move the way in first.
- [Back up and restore](back-up-and-restore.md): take the copy, and prove that it restores.
