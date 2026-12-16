# Your first change

In this tutorial you make a real change to a unit, without a cluster and
without risk: you edit a manifest, watch the gates judge it, and read
exactly what it would do to production. By the end you will know the loop
every change here goes through. It takes about thirty minutes.

> **For:** a newcomer with the repository cloned. **Before:**
> [A tour of the estate](tour.md). **Next:** [Develop](../guides/develop.md)
> for the full rules, [Test](../guides/test.md) for what each gate proves.

## What you need

A Mac or Linux machine with the repository cloned, and the command-line
tools the gates use. Ask the Makefile which ones you have:

```bash
make check-tools
```

Each line shows a tick or a cross. Also check `python3`, Docker with
space for PostgreSQL, the Helm unittest plugin and the Ansible collections
(`cd src/ansible && ansible-galaxy collection install -r requirements.yml`).
Run the tutorial from the repository root on a clean checkout of `main`.
Run `git status --short` first and keep unrelated edits out of this checkout.

`orbctl` is only needed to create the
virtual machine, which this tutorial never does. Install anything else that
is missing before continuing; the exact versions CI uses are in
[Versions](../reference/versions.md).

## 1. Run the gates on a clean tree

```bash
make check
```

This runs what CI runs on a pull request, except for the upgrade rehearsal and
the containerised alert engine: linters, the charts' unit tests, the alert rule tests,
the drift checks of every generated file, a secret scan and the
documentation gates. It should end green. If it does not on a fresh clone,
stop and fix your tools: nothing else in this tutorial will make sense on a
red tree.

## 2. See what the cluster would run

```bash
make render-diff
```

This renders every platform unit twice, once at `origin/main` and once in
your working tree, and prints the difference in terms that matter: volumes
and their directories first, then each workload's image, memory, secrets,
routes and network peers. On a clean tree it ends with `no difference`.

Remember this command. It is how a reviewer, human or agent, reads a change
here: not the YAML diff, but what the YAML diff does.

## 3. Make a change

Open the manifest of the smallest unit, the public health relay:

```bash
$EDITOR src/kubernetes/services/telemetry/health/manifest.yaml
```

Find the `resources` block of its workload and change `memory: 16Mi` to
`memory: 24Mi`. Save, then ask again what changed:

```bash
make render-diff
```

One workload differs, and the output shows its request going from 16Mi to
24Mi and its limit from 32Mi to 48Mi. Notice what you did not write: the
limit moved too, because the chart derives it as twice the request. Nothing
else differs. That is a small, reviewable change.

## 4. Break a rule on purpose

Now learn what the gates refuse. In the same file, add a key the schema
does not know, under `identity`:

```yaml
identity:
  flavour: vanilla
```

Run the chart gate alone:

```bash
make check-charts
```

It fails and names the key: `additional properties 'flavour' not allowed`.
The schema is strict, so a typo never becomes a silently ignored setting.
Remove the line.

Try a second one. Change `identity.name` to another word and run the same
command. It fails again, this time with a diff: the catalog generated from
the tree no longer matches the committed one, because a unit's name is
derived into many places. A name is not something one file may change
alone. Put it back.

## 5. Look at a boundary

Open the manifest of the knowledge base and of the MCP gateway side by side:

```bash
$EDITOR src/kubernetes/services/workspace/openknowledge/manifest.yaml \
        src/kubernetes/services/ai/agentgateway/manifest.yaml
```

In the first, find the `exposes` entry of kind `mcp` and its `to`. In the
second, find `consumes`. Each names the other: a flow needs both
signatures. Replace the MCP entry's `to: [agentgateway]`
in OpenKnowledge with `to: [plan]`. Run `make check-generated`. The generator
stops at `empty or duplicate gateway target`. The MCP gateway has no
remaining target for that endpoint. Restore the line and rerun the check.
Removing a consumer alone would only narrow egress. It need not make a
render fail.

## 6. Leave the tree as you found it

```bash
git restore -- src/kubernetes/services/telemetry/health/manifest.yaml \
  src/kubernetes/services/workspace/openknowledge/manifest.yaml
make render-diff
```

It ends with `no difference` again.

## What you have learned

- A unit is one folder and one manifest, and a change is usually one line.
- `make check` is the gate; `make render-diff` is the meaning.
- The schema refuses what it does not know, and names are derived, not
  chosen.
- A flow between two units is written twice on purpose.

A real change continues from here with a pull request. The pipeline
rehearses the upgrade on a disposable cluster, deploys on merge and verifies
the live platform: [Delivery](../concepts/delivery.md). What a change owes
before it is committed is [Develop](../guides/develop.md).
