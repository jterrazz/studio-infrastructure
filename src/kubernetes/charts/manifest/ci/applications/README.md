# The applications, as `manifest.yaml`

Copies of each application's `.infrastructure/manifest.yaml` (studio-console's is in
studio-os, under its console app's folder). They are fixtures:
`../../tests/applications_test.yaml` renders each one in every environment it declares, and
`../../tests/storage_paths_test.yaml` pins the directory of each volume, where its data is.
A copy here does not deploy anything: the application's own repository holds the truth.

`studio-prober.yaml` and `studio-portal.yaml` are the two platform Applications
`../../files/grants.yaml` names: the only manifests that may consume `records` (and, for the
prober, `checked-units`). `../../tests/grants_test.yaml` renders them.
