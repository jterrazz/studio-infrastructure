# The five applications, as `manifest.yaml`

What each application's `.infrastructure/manifest.yaml` (in studio-os, under its console app's folder) was when its repository moved to this chart on 2026-12-15: its `application.yaml` of 2026-12-14,
key for key, in the v2 shape. Each repository now owns its copy, which may have moved on. They are fixtures: `../../tests/applications_test.yaml` renders each
one in every environment it declares, and `../../tests/storage_paths_test.yaml` pins the directory of
each volume, which is where the data is today.

A repository copies its file as is. Two things are its own to settle: `identity.title`,
`identity.description` and `identity.links`, written here from what the application visibly
is; and its dashboards and alert rules, which move from `.infrastructure/{dashboards,alerts}/`
to `.infrastructure/telemetry/{dashboards,alerts}/` unchanged.

`studio-prober.yaml` and `studio-portal.yaml` are the two platform Applications
`../../files/grants.yaml` names, as their repositories must write them: the only manifests
that may consume `records` (and, for the prober, `checked-units`). `../../tests/grants_test.yaml`
renders them.
