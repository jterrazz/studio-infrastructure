# Develop

Make a first change to the platform, see what it would do, and send it. You can do all of
this on a clone, without access to the machine.

To add something new, start from its own guide:
[a service](../../src/kubernetes/services/README.md#add-a-service),
[an application](add-an-application.md), [an alert](add-an-alert.md) or
[an MCP server](../../src/kubernetes/services/ai/agentgateway/README.md#expose-an-mcp-server).

## The loop

```text
 edit a source file
        │
 make generate   what derives from it
        │
 make diff       what would change
        │
 make check      what CI will say
        │
 pull request ── merge deploys
```

1. **Edit the source**, never a file in a `generated/` folder.
2. **`make generate`** rewrites what derives from it.
3. **`make diff`** compares the objects the cluster would run with those of `main`. It needs no
   cluster. **Read its first section, the volumes**: a line that differs there is a database that
   would start empty.
4. **`make check`** runs the same tests as CI. `make doctor` lists the tools you miss.
   Ruff follows Git’s ignore rules. Store local data in `/data/` at the repository root so
   the Python scripts under `tools/data/` stay in the check.
5. **Open a pull request.** Once merged, it [goes online](release.md).

### Read a rename

`> Kind old -> new (renamed)` means that one object goes and a very similar one comes.

- **The cluster still deletes the old one** and creates the new one. It does not rename.
- **`follows the name`** lists what changed only because of the name. **`differs`** lists the rest.
  Read that part.
- **Check the old name on each line.** Two objects that differ only by name look like a rename even
  when they are not.

A deletion that takes data or other objects with it, such as a namespace, is never shown as a
rename.

## Before you commit

Besides a green check, a change owes:

- **Its page.** The page that explains the subject changes in the same commit.
- **Its snapshots, read.** If a snapshot test fails, read the difference, then accept it with
  `helm unittest -u`.
- **A chart version**, if anything under `charts/manifest` changed:
  1. raise `version:` in `Chart.yaml`;
  2. add a line to `CHANGELOG.md`;
  3. run `make chart-digest`, and add `<version> <digest>` to `charts/manifest.digests`.

  Changing what a service exposes also needs a new version, because the chart contains the list of
  services that applications read.
- **Its decision**, if it contradicts a [decision record](../decisions/).

## Where a fact goes

**Every fact has one home.** In December 2026, a review found forty facts written by hand in two
places, some of them already different. Answer these questions in order. The first yes tells you
where to write.

| Question | Home |
| --- | --- |
| 1. Can it be computed from something that exists? | nowhere: write a generator |
| 2. Does it describe one unit? | that unit's folder |
| 3. Does it give someone a right? | `policy/` |
| 4. Must two parties read it the same way? | a contract, versioned with whoever provides it |
| 5. Is it code? | the mechanism: a chart, a role, a script |
| 6. None of these | a test, beside what it proves |

**One repetition is on purpose.** When a service lets an application call it, both files say so:
one in `to`, the other in `consumes`. If the platform wrote one from the other, the caller could
let itself in ([why](../decisions/043-sharing.md)).

## Editing config

1. **Look up the tool's own default first**, with `helm show values` or `--help`. Delete a value
   equal to it. Beside one that differs, write why.
2. **Prefer the default** when it fails faster, uses less memory or removes a moving part.
3. **Set a key in one place**, and add none that nothing reads.
4. **Leave a format to its owner**: ours in `manifest.yaml`, Grafana's in `telemetry/`, a tool's in
   `upstream/` ([a unit's folder](../../src/kubernetes/README.md#a-units-folder)).
5. **When you delete a value, search for what pointed at it.**

### Comment keywords

A comment tells the next person what breaks if they touch the line. In a script, a YAML file or a
template, it opens with one of four words, and `make check-docs` enforces it.

| Keyword | Says | Example |
| --- | --- | --- |
| `invariant:` | this must match that | "ports are pod ports everywhere" |
| `hazard:` | change it, and something breaks or data moves | "hostPath.type is immutable" |
| `outside:` | a fact from a system we do not own | "OrbStack VMs ship without sshd" |
| `value:` | why this number | "seven nights: a loss costs a day" |

Keep it to one line. History goes in a decision, cited as `(ADR-NNN)`.

## Rules that bite

### Volumes

- **A volume's directory is written, never computed**, and a test lists each one. Change a line of
  `storage_test.yaml` only when you move the data it names.
- **Some fields can never change**: a Deployment's selector, a volume's `hostPath.type`, a binding's
  `roleRef`. The object must be deleted and created again
  ([how](operate.md#objects-that-need-a-step-before-they-move)).

### Network

- **A rule names the pod's port**, not the Service's. A caller on the machine's own network is
  matched by address only ([why](../decisions/011-every-namespace-is-default-deny.md)).
- **The `kube-system` policy must admit k3s' load balancer.** Without it, public sites work and every
  private address is refused ([why](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).
- **A wildcard covers one label**: `svc.internal`, never `a.b.internal`.
- **Deleting an entry of `dns_records` leaves its DNS record.** Delete it in Cloudflare.
- **A new public domain** needs TLS mode Full (Strict), and a line in the
  [edge rules](../../src/kubernetes/policy/README.md#the-edge).

### The node

- **CI never applies a machine role.** After the merge, run `make deploy` on the cluster's Mac
  ([why](../../ansible/README.md#two-playbooks-two-owners)).
- **Settings** are in `ansible/inventories/group_vars/all/`. A role's defaults hold what nobody
  should touch.
- **A comment in a file sent to the machine is part of that file.** Editing one in a k3s template
  restarts k3s.
- **A new OrbStack image** needs a review of `tools/deliver/deploy.sh` and of the roles `node_base`
  and `node_resolved`, which repair its quirks.

### Versions

Everything is pinned, so that nothing changes on a day nobody chose. Tools and k3s are in
`versions.yaml`. Images and other people's charts are in their unit's manifest.

After an edit, compare the digest with the publisher's, then run `make generate`. Upgrades are made
by hand, in groups tested together.

- **k3s** never skips a minor version. It brings its own Traefik, so review both.
- **helm** must match the version studio-actions uses. Two versions could give one chart two
  digests.

## How a decision is made

Agents propose. A second one challenges the proposal with evidence. The maintainer decides.

A choice that shapes the repository becomes a [decision record](../decisions/). An agent writes it
as `Proposed`, and only the maintainer writes `Accepted`. After that it is history: it says what was
chosen that day and why. If the choice changes, a new record replaces it.

A large change follows one path: list what runs, design, challenge, rehearse, then
[one window](run-a-migration-window.md).

## Writing documentation

[Write docs](write-docs.md) says how. Two rules say when:

- **A page exists only if a reader would act wrongly without it**, and no code, comment or command
  can say it instead. A folder's explanation is its own README.
- **Print what can be printed**: `make -s generate VIEW=<alerts|hosts|services|secrets|manifest>`.

## If it goes wrong

| What you see | Why | Do this |
| --- | --- | --- |
| `check-generated` fails | a derived file is behind its source | `make generate`, then commit |
| `check-chart` fails on the digest | the chart changed, its version did not | [raise it](#before-you-commit) |
| A snapshot fails | the result changed | read the difference. If you meant it, `helm unittest -u` |
| `make diff` shows one object removed and one added | a deletion, or a rename it could not prove | compare the two |
| A render fails with "does not admit" | the service does not name its caller | add the caller to its `to`, then `make generate` |

## Next

- [Test](test.md): what each check proves.
- [Release](release.md): what happens after the merge, and how to undo it.
