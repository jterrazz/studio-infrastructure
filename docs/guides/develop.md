# Developing

How to make a change here: the loop, what a change owes before it is
committed, and the rules for config, comments and pages.

> Before: [Units](../concepts/units.md), [Sharing](../concepts/sharing.md).
> Next: [Test](test.md), then [Release](release.md).

Adding something new has its own guide: [a service](add-a-service.md),
[an application](add-an-application.md), [a check](add-a-check.md),
[an alert](add-an-alert.md), [an MCP server](expose-an-mcp.md).

## The loop

```mermaid
flowchart LR
  E["Edit the source"] --> G["make generate"]
  G --> R["make diff"]
  R --> C["make check"]
  C --> P["Pull request"]
  P --> M["Merge deploys"]
```

1. **Edit the source**, never a file under `generated/`.
2. **`make generate`** rewrites what derives from it.
3. **`make diff`** shows what the cluster would run, compared with a git ref,
   without a cluster. Its first section is the volumes: a line that differs
   there is a database that would start empty.
4. **`make check`** runs what CI runs on the tree.
5. **Open a pull request.** Merging it deploys ([Release](release.md)).

## Before you commit

Beyond a green check, a change owes:

- **A chart version, if the chart changed.** Any change under `charts/manifest`
  (templates, schema, defaults, `files/`) bumps `version:` in `Chart.yaml`, adds
  a line to `CHANGELOG.md`, and appends `<version> <digest>` to
  `src/kubernetes/charts/manifest.digests`. `make chart-digest` prints the
  digest. What a service exposes counts too: the catalog travels in the chart.
- **Its snapshots, read.** Read the failing diff first, then regenerate with
  `helm unittest -u`.
- **Its page.** The page that owns the subject changes in the same commit.
- **Its decision.** A choice that contradicts a record needs a new one, left
  `Proposed`.

## Editing config

The best comment is a deleted line of config.

1. **Check the upstream default first** (`helm show values <chart> --version
   <pin>`, or the binary's `--help`). A value equal to the default is deleted.
   One that differs keeps one line saying why.
2. **Never default a key in two places**, and never add one nothing sets.
3. **Prefer the default when it fails faster, uses less memory or removes a
   moving part.** Give the gain in numbers.
4. **Say it once.** The decision holds the why, the guide the how, the comment
   the hazard on that line, the unit's README what the code cannot say. When
   you delete a value, search for what pointed at it.
5. **Put the file where its format's owner says**: ours in `manifest.yaml`,
   Grafana's in `telemetry/`, a tool's in `upstream/`
   ([Units](../concepts/units.md#the-folder)).

Where a new shared fact goes is one ordered question, in
[Sharing](../concepts/sharing.md#where-a-new-fact-goes).

### Comment keywords

Every comment in a script, a YAML file or a template opens with one of four
words. It tells the next reader what breaks if they touch the line.
`make check-docs` enforces it.

| Keyword | Says | Example |
| --- | --- | --- |
| `invariant:` | this must match that | "ports are pod ports everywhere" |
| `hazard:` | change it and something breaks or data moves | "hostPath.type is immutable" |
| `outside:` | a fact of a system beyond this tree | "OrbStack VMs ship without sshd" |
| `value:` | why this number | "seven nights: a loss costs a day" |

One line where possible. History and alternatives go in a decision, cited as
`(ADR-NNN)`. A temporary hazard states its constraint here, and its removal is
a task in Kaneo.

A comment inside a file rendered onto the node is part of that file: editing
one in a k3s template restarts k3s.

## Rules that bite

### Volumes

- A volume's directory is written, never derived, and `storage_test.yaml` in
  the chart pins each service's. Change a line there only with the migration of
  the data it names.
- Some fields are immutable: a Deployment's selector, a volume's
  `hostPath.type`, a binding's `roleRef`. They mean delete and recreate
  ([Operate](operate.md#objects-that-need-a-gesture-before-they-move)).

### Network

- Ports in a policy are the pod's ports. A client on the host's network
  matches an address range only
  ([ADR-011](../decisions/011-every-namespace-is-default-deny.md)).
- The `kube-system` policy must admit k3s' load balancer. Without it the public
  sites work and every tailnet client is refused
  ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).
- A wildcard covers one label: `svc.internal`, never `a.b.internal`.
- Removing an entry from `dns_records` does not delete its DNS record. Delete it
  in Cloudflare.
- A new public zone needs TLS mode Full (Strict) and a line in the
  [edge rules](check-the-edge.md).

### The node

- `src/ansible/inventories/group_vars/all/` holds its settings, one file per
  concern. Role defaults hold what nobody should touch.
- A role does one thing to one system. A change to a host role ships with `make
  deploy`, never through CI ([The
  node](../concepts/node.md#two-playbooks-two-owners)).
- Every new OrbStack image needs a review of `tools/deliver/deploy.sh` and the
  roles `node_base` and `node_resolved`, which repair its quirks: no sshd, a
  resolver that drops queries.

### Versions

- Tools are pinned in `versions.yaml` with their digests; images and upstream
  charts in their own manifests. Run `make generate` after an edit.

## Writing the manual

- **One subject, one page**, in `start/`, `concepts/`, `guides/` or
  `reference/`, with one row in the map, `docs/README.md`.
- **Open with the answer.** The first two sentences must be enough for a reader
  who stops there.
- **A concept explains why** and copies no value. **A guide ends on a proof.**
  **A reference is for looking up.** Print a derived view with
  `make -s generate VIEW=<alerts|hosts|services|secrets|manifest>` rather than
  copying it.
- **Write for someone who has never seen the project.** Define a term at its first
  use, or link the [glossary](../reference/glossary.md). Say who acts: "the deploy
  writes the Secret", not "the Secret is written".
- **One idea per sentence, one subject per paragraph.** Steps are numbered,
  choices are tables, reasons are prose. Cut any sentence whose loss changes
  nothing for the reader.
- **Give the reason with the rule.** A command says what to expect from it, and a
  warning says what breaks.
- **A decision states what holds today.** When the tree changes, edit it in
  place and add a line under its `## Revisions`.
- **`make check-docs`** refuses em dashes, paragraphs over twelve lines,
  code blocks without a pause, orphan pages and dead links.

## Prove it

`make check` is green, `make diff` shows only what you meant, and the pull
request's Check passes, upgrade test included.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| `check-generated` fails | a derived file is behind its source | `make generate`, commit |
| `check-chart` fails on the digest | the chart changed without a new version | bump `Chart.yaml`, then append the new digest |
| A snapshot fails | the render changed | read the diff; if intended, `helm unittest -u` |
| `make diff` shows one object removed and one added | a rename | read the two halves as one change |
| A render fails with "does not admit" | the provider's consent is missing | add the consumer to its `to`, regenerate |
