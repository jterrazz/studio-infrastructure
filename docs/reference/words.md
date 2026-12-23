# Words

The words this repository uses in its own way, one sentence and one example each.

## What runs

- **Unit**: one thing that is described and watched, with one `manifest.yaml` and one name.
  Grafana is a unit, and so is `signews-web`.
- **Manifest**: the file that says what a unit is, and that the platform turns into everything
  else. [See one](../start/try-it.md).
- **Service**: a unit made of someone else's software, described here. Example: Kaneo, the task
  board.
- **Application**: a unit made of the founder's code, described in its own repository. Example:
  `signews-api`.
- **Host**, with a capital: the unit that watches the machine itself, such as its disk and its
  backups. It runs no program.
- **Capability**: what a tool brings, and the folder it is filed under. Grafana is under
  `telemetry`.
- **Platform**: the machine and its services, without the applications. Merging here deploys the
  platform.
- **Estate**: the platform and the applications together. If the Mac stops, the whole estate stops.
- **Studio OS**: the founder's private screen, which shows the estate. Example: which units are broken
  now.
- **Record**: what a unit publishes about itself in the cluster. `my-app`'s Record says "check me at
  `/health`".

## Who may reach what

- **Tailnet**: the private network of the founder's devices and of CI jobs, on Tailscale. Grafana opens there
  and nowhere else.
- **Tunnel**: the line the cluster opens to Cloudflare, and that visitors come down. No port is open
  on the Mac.
- **Entrance**: one of Traefik's two doors, one for the tunnel and one for the tailnet. Its settings
  say *entrypoint*.
- **Connection**: a right to talk, which exists only when both sides name each other. If `my-app`
  names Kaneo and Kaneo does not name it back, the build stops.
- **Catalog**: the generated list of what each service offers, and to whom. It is how the build
  knew that Kaneo had not agreed.
- **Grant**: a line in `policy/` that gives one unit a right. Example: `signews-web` may answer for
  `sig.news`.
- **Admission**: the moment the cluster accepts or refuses an object. An application that writes in
  another's namespace is refused there.
- **GitHub identity**: the short-lived proof GitHub gives a job, also called OIDC. It says "this is
  `signews-web`, on `main`", so no key has to be stored.
- **Operator**: a program that watches the cluster and keeps something in line with it. The Infisical
  operator copies each unit's secrets into its namespace.

## How it changes

- **Chart**: the template that turns a manifest into Kubernetes objects. `my-app`'s one file becomes
  ten.
- **Pin**: an exact version, written down. An application pins its chart, so nothing changes under it.
- **Digest**: the fingerprint of a file or an image, such as `sha256:4df8…`. A name can move to
  another image, a digest cannot.
- **Rehearsal**: the real deploy, run first on a cluster that is then thrown away. It catches a field
  the cluster refuses to change.
- **Vantage**: the place a test runs from: the internet, the tailnet or the machine. A private site
  must answer from the second and stay silent from the first.
- **Smoke test**: a quick question to each live address after a deploy. Does `sig.news` answer 200?
- **Fleet**: every application, with the exact version it runs. It is recorded before a rebuild, then
  replayed.
- **Window**: a planned moment when changes are frozen and a short cut is accepted. Example:
  [17 December 2026](../concepts/stories.md#the-cut-nobody-explained).
- **Repave**: delete the virtual machine and rebuild it, data kept.
  [The steps](../guides/repave-the-cluster.md).

## When it breaks

- **Check**: one question that says whether a unit does its job, such as "does `/health` answer 200?"
  The **prober** asks them all every minute.
- **Relay**: `studio-alerts`, which turns an alert into one Slack message and keeps it up to date.
- **Heartbeat**: a sign of life expected on time. If the daily tests stop sending theirs, the outside
  monitor writes.
- **Export** and **snapshot**: the two backups. The first runs every night while everything works, the
  second every month with the cluster stopped. [What each one protects](../concepts/data.md).
