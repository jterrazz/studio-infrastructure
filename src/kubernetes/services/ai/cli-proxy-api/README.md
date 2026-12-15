# cli-proxy-api

The `intelligence` capability: the model gateway every application calls, holding the
estate's one Claude subscription login. Private at `intelligence.internal.jterrazz.com`
for the founder, and in the cluster for the applications that consume it.

## Why it is here

One login, many callers: applications write `consumes: [intelligence]` and get
`STUDIO_INTELLIGENCE_BASE_URL`, never a provider key. It runs upstream's own image; it
was an application (`studio-intelligence`) before the restructure, and is a Service now
that nothing of its code is the founder's
([ADR-037](../../../../../docs/decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

## Boundaries

- **No client key exists on purpose**: the applications its `to` names and the tailnet
  route are its whole boundary. Adding a caller is a line in its `to`.
- It reaches the model providers and nothing else.
- Its check proves it lists models, not that the subscription answers: a completion
  would spend it on every probe. The two log rules of `telemetry/alerts` are the proof.

## Not in code

- The login lives in its volume (`auth-dir`), made through the management panel, whose
  password `MANAGEMENT_PASSWORD` is in `/services/ai/cli-proxy-api` (today
  `/studio-intelligence`).
- The data directory keeps the old name, `/var/lib/k8s-data/studio-intelligence`.
- Upstream's image declares no user; it runs as the chart's uid 1000, with the live login,
  since 2026-12-15 (signews-api's calls succeed through it).
- Its two alert rules link their runbook, `log-in-to-claude.md`, in the retired
  `studio-intelligence` repository: it moves here before that repository is archived.
