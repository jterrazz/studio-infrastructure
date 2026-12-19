# Kaneo

The founder tracks projects and tasks at [Kaneo](https://kaneo.internal.jterrazz.com).
One tailnet route serves the board and its API. The
[upstream image](https://github.com/usekaneo/kaneo/tree/v2.53.0) starts the
API, migrates PostgreSQL and starts nginx on port 5173 after the API is ready.
Recreate keeps two versions from migrating the same database.

## Boundaries and recovery

The unit has no internet grant. The gateway holds a device session for MCP. Its renewer checks the sliding expiry hourly.
The route excludes MCP and registration. The first user becomes instance
admin even when registration is disabled, so bootstrap happens through the
pod's loopback interface. Later password registrations and guests are disabled.
A 200 on the board proves the HTML is served. An anonymous request to
`/api/workspace` must still fail with 401.

All persistent data lives in the dedicated PostgreSQL 18 volume. The nightly
export discovers it as `kaneo-postgres`. Before an upgrade run the
[restore drill](../../../../../docs/guides/back-up-and-restore.md).
A migration failure leaves the API unready. Restore the pre-upgrade dump
before reverting an incompatible schema.

## Not in code

- Infisical prod, `/services/workspace/kaneo` holds `POSTGRES_PASSWORD`
  for both workloads and `AUTH_SECRET` for the application. Generate each
  independently with 32 random bytes. Changing the latter ends sessions.
- The founder's local account and private board are created through the API.
  The founder keeps the password outside the service folder. No user identity
  provider is configured.
- Uploads require a browser-reachable S3 endpoint for signed PUT requests.
  This installation has no object endpoint. Use task text and links.

## Alerts

### web-answers

Why: the board needs the HTML shell even when the API answers.

Respond: check the nginx startup and the response type on the root path.

### api-answers

Why: a cached board can still display while task reads fail.

Respond: check startup migrations and the API health response. Sign in
and open a project after recovery.

### postgres

Why: an unavailable database replica prevents the board from saving edits.

Respond: check the claim, data directory and database readiness before
following the restore guide.
