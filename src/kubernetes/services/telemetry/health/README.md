# Health

An external monitor requests [the verdict](https://health.jterrazz.com/healthz)
through the tunnel. A 200 means the last cycle is fresh and no critical service check
is firing. Alert on any other result, including a timeout. The response carries
only `status` and `checked_at`. An unreachable upstream returns 503 with a null
timestamp. The monitor belongs outside the cluster so a machine outage pages
the owner too.

The [manifest](manifest.yaml) owns the route. [nginx](upstream/nginx.conf)
only sends a GET to the prober's verdict port. The application must grant
`health` that port using manifest 2.3.1 or later. A persistent 503 with a null
timestamp warrants checking that release, its Service port and the last
completed cycle. The relay's own readiness is TCP, independent of the verdict.

[ADR-035](../../../../../docs/decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)
explains the split.

## Alerts

On a non-200, inspect the last completed cycle, discovery freshness and critical
service identities. A null timestamp can also mean the relay could not reach the
prober. Verify the public status and a current timestamp from outside. Never add a
self-check through this route.
