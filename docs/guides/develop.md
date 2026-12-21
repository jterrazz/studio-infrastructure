# Developing

How to make a change here: the loop, what a change owes before it is
committed, and the rules for config, comments and pages.

Adding something new has its own guide: [a service](../../src/kubernetes/services/README.md#add-a-service),
[an application](add-an-application.md), [a check](add-an-alert.md#declare-a-check),
[an alert](add-an-alert.md), [an MCP server](../../src/kubernetes/services/ai/agentgateway/README.md#expose-an-mcp-server).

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

### Read a rename

`make diff` prints `> Kind old -> new (renamed)` when a removed and an added object
are each other's only match. The cluster still deletes the old object and creates
the new one.

- **What matches**: objects 85% alike once their own names are masked, on the whole
  object and on the fields that no other object of the kind has. A volume or a claim
  matches only on the same directory.
- **What never does**: a Namespace, a StatefulSet or a CustomResourceDefinition.
  These, and anything less certain, stay one `-` and one `+`.
- **`follows the name`** lists the fields that changed only with the name, a hostname
  included. **`differs`** lists the other changes.

Read the old name on each `>` line: two objects identical but for their names cannot
be told from a rename.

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

## Where a fact goes

**Every fact has one home.** A review in December 2026 found forty facts written by hand in two places. Take the first yes:

```mermaid
flowchart TB
  q1{"Can it be computed<br/>from something that exists?"} -- yes --> derived["Derived:<br/>write a generator"]
  q1 -- no --> q2{"Does it describe one unit?"}
  q2 -- yes --> decl["Declaration:<br/>the unit's folder"]
  q2 -- no --> q3{"Does it give someone a right?"}
  q3 -- yes --> policy["Policy"]
  q3 -- no --> q4{"Must two parties<br/>read it alike?"}

  q4 -- yes --> contract["Contract:<br/>versioned with its producer"]
  q4 -- no --> q5{"Is it code?"}
  q5 -- yes --> mech["Mechanism"]
  q5 -- no --> proof["Proof:<br/>beside what it proves"]
```

**A value written by hand in two files is a defect, unless one is a consent.** A provider's `to` and a consumer's `consumes` look like a
repetition. They are two signatures: deriving a permission from a request would let the caller admit itself
([ADR-043](../decisions/043-sharing.md)).

## Editing config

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
   ([a unit's folder](../../src/kubernetes/README.md#a-units-folder)).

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
  [edge rules](../../src/kubernetes/policy/README.md#the-edge).

### The node

- `src/ansible/inventories/group_vars/all/` holds its settings, one file per
  concern. Role defaults hold what nobody should touch.
- A role does one thing to one system. A change to a host role ships with `make
  deploy`, never through CI ([The
  node](../../src/ansible/README.md#two-playbooks-two-owners)).
- Every new OrbStack image needs a review of `tools/deliver/deploy.sh` and the
  roles `node_base` and `node_resolved`, which repair its quirks: no sshd, a
  resolver that drops queries.

### Versions

Everything is pinned, so that nothing changes on a day nobody chose. Tools and k3s are in `versions.yaml` with their digests, images and
upstream charts in their own manifests. After an edit, check the digest against the publisher's and run `make generate`. Renovate is off
here: upgrades are made by hand, in groups tested together.

- **k3s** never skips a minor version, and brings its own Traefik. Review both in one change.
- **helm** must match the one studio-actions uses. Two versions could give one chart two digests.

## How a decision is made

The founder decides. Agents propose, and a second agent, of another model
where possible, challenges the proposal with evidence before anything runs.
Large changes follow one sequence: inventory of the live system, design,
counter-review, rehearsal on a throwaway cluster, one window.

A choice that shapes the tree becomes a [decision record](../decisions/). An
agent writes it `Proposed`; only the founder writes `Accepted`. From then on it is
history: it says what was decided that day and why. The current state is in the
code and beside it.

## Writing documentation

**A page exists only if a reader would act wrongly without it**, and no code, schema, comment or `make` view can say it instead. When in
doubt, delete.

- **The explanation of a folder is that folder's README**, changed in the same commit as the folder. `docs/` holds only what belongs to none.
- **No folder gets a README for symmetry.** If the code says it, there is nothing to write.
- **Keep the why, the limits, the order of operations, and what lives outside the tree.** Print the rest:
  `make -s generate VIEW=<alerts|hosts|services|secrets|manifest>`.
- **Open with the answer.** The first two sentences must be enough for a reader who stops there.
- **One idea per sentence.** Say who acts: "the deploy writes the Secret", not "the Secret is written". Define a term at its first use.
- **Give the reason with the rule.** A guide ends on a proof, and a warning says what breaks.
- **A decision is history.** Once accepted, it is not kept up to date: the code and the README beside it say what holds today. When the choice
  itself changes, write a new record that supersedes it.

`make check-docs` refuses dead links, orphan pages and long paragraphs. It cannot tell that a page is useless: that is the reviewer's work.

## Prove it

`make check` is green, `make diff` shows only what you meant, and the pull
request's Check passes, upgrade test included.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| `check-generated` fails | a derived file is behind its source | `make generate`, commit |
| `check-chart` fails on the digest | the chart changed without a new version | bump `Chart.yaml`, then append the new digest |
| A snapshot fails | the render changed | read the diff; if intended, `helm unittest -u` |
| `make diff` shows one object removed and one added | a real deletion, or a rename it could not prove | compare the two ([Read a rename](#read-a-rename)) |
| A render fails with "does not admit" | the provider's consent is missing | add the consumer to its `to`, regenerate |
