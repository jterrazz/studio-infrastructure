# Add a check

How a unit declares one more thing that must be true about it. The prober then
verifies it every minute, Studio OS shows it, and a failure sends a message.

> Before: [Health](../concepts/health.md). Next:
> [Add an alert](add-an-alert.md). Every key:
> [the manifest reference](../reference/manifest.md#health).

## 1. Make sure it is a check

A check says "my unit keeps this promise", and proves it by calling the unit or
reading its metric. Three cases look alike and are not.

| The case | What it is |
| --- | --- |
| A route, or an MCP endpoint | already checked, unless its smoke test is off, is a `POST`, or the route only redirects. Write nothing |
| Restarting the pod would fix it | a probe, in `health.probes` |
| One fact about many things: certificates, crash loops, disks | an alert rule, in `src/kubernetes/host/` |

## 2. Choose its type

| The promise | Write |
| --- | --- |
| It answers on a path | `http: { connection: <entry>, path: /readyz }` |
| Its answer holds a value, or a fresh date | `http`, with `match: { ready: true }` or `maxAge: { lastSync: 15m }` |
| A port `exposes` does not name answers | `http` or `tcp`, with `workload:` and `port:` |
| An MCP server lists its tools | `mcp: { connection: <entry>, minTools: 1 }` |
| A metric stays on the right side of a line | `metric: { query: ..., below: 1 }` |

A `metric` check fails when its query finds nothing. Write `absent: ok` only for a
counter that appears with the first failure.

## 3. Write it

```yaml
health:
  checks:
    - name: sync-fresh
      level: service
      severity: warning
      for: 15m
      http:
        workload: openknowledge-server
        path: /api/sync/status
        match: { synced: true }
        maxAge: { lastPullOkUtc: 15m }
```

| Key | Choose |
| --- | --- |
| `name` | what holds, in the affirmative: `api-answers`, `sync-fresh` |
| `level` | `service` if the unit is down without it, `detail` if it explains why. Both send a message |
| `severity` | `critical` for harm outside now, or a loss within hours. Everything else is `warning`, including every internal tool and all of staging |
| `for` | how long it must fail before it counts. Five minutes by default |

Four limits apply, and the API server or admission enforces the first two:

- **It only reads**: `GET` or `HEAD`.
- **It calls its own unit**, never another.
- **It sends no credential.** If the fact needs one, expose an endpoint that does
  the work and answers only whether it is well.
- **Its path is the workload's own**, not the one the public route shows. In
  `match`, write a list index in brackets: `data[0].object`.

## 4. Explain it

In the unit's README, under `## Alerts`, add a `### <check name>` entry with
`Why:` and `Respond:`
([how to write them](add-an-alert.md#5-give-it-a-reason-and-a-response)). Free
checks need one too.

For a service of this repository, the check also changes the catalog. Raise the
chart's version ([Develop](develop.md#before-you-commit)).

```bash
make generate
make check
```

## Prove it

After the deploy:

1. `kubectl get record <unit> -n <namespace> -o yaml` shows the check, with its
   address resolved.
2. Within a minute, Studio OS shows it green.
3. Where it is safe, make it fail once. The message must arrive after `for`, and
   turn green afterwards.

## If it goes wrong

| Symptom | Cause and gesture |
| --- | --- |
| The render asks for a `port` | the workload declares none: add `port:` to the check |
| It never appears in Studio OS | the Record was refused. Look for `record-identity` in the deploy's log |
| It fails with `body` or `content-type` | it reads the workload's answer, not the route's. Compare with a request from inside the cluster |
| It flaps | lengthen `for` before you loosen the promise |
| It passed while the unit was broken | it proves only what it reads. Tighten `match` |
