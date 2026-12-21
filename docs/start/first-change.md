# Your first change

You change one line, read what it would do to production, then break two rules on purpose to see
what stops you. Nothing you do here reaches the cluster. Allow thirty minutes.

> Before: [A tour of the estate](tour.md). Next: [Develop](../guides/develop.md).

## What you need

A Mac or a Linux machine, a clean checkout of `main`, and a few tools. Ask which ones are
missing:

```bash
git status --short      # must print nothing
make doctor             # a tick or a cross per tool
```

You also need Python 3, Docker, the Helm unittest plugin and the Ansible collections:

```bash
cd src/ansible && ansible-galaxy collection install -r requirements.yml && cd ../..
```

You can ignore `orbctl`, which only creates the virtual machine.

## 1. Check that the tree is healthy

```bash
make check
```

This runs what CI runs on the files: the charts' tests, the alert rules' tests, a search for secrets,
this manual's own rules. It must end green. If it does not on a fresh clone, fix your tools before you
continue.

## 2. See what the cluster would run

```bash
make diff
```

It renders the whole platform twice, from `origin/main` and from your files, and prints the difference
in useful terms: volumes, images, memory, secrets, routes. It ends with `no difference`.

**Remember this command.** A diff of the YAML says what you typed. This one says what it does.

## 3. Change one line

Open the smallest unit, the relay of the public verdict:

```bash
$EDITOR src/kubernetes/services/telemetry/health/manifest.yaml
```

Change `memory: 16Mi` to `memory: 24Mi`, save, and run `make diff` again.

One workload differs. Its request goes from 16Mi to 24Mi, and **its limit from 32Mi to 48Mi**, which you
did not write: the chart derives it, as twice the request.

## 4. Break a rule: an unknown key

In the same file, add a key that does not exist:

```yaml
identity:
  flavour: vanilla
```

```bash
make check-charts
```

It fails and names the key: `additional properties 'flavour' not allowed`. A typing mistake never
becomes a setting that is silently ignored. Remove the line.

## 5. Break a rule: a one-sided flow

Open two manifests side by side, the knowledge base and the gateway that gives AI agents their tools:

```bash
$EDITOR src/kubernetes/services/workspace/openknowledge/manifest.yaml \
        src/kubernetes/services/ai/agentgateway/manifest.yaml
```

In the first, find the entry of kind `mcp` and its `to: [agentgateway]`. In the second, find
`openknowledge` under `consumes`. Each names the other: that is what opens the flow.

Now change the first to `to: [kaneo]` and run:

```bash
make check-generated
```

It stops with `empty or duplicate gateway target`. The gateway still expects a server that no longer
offers itself to it. Put the line back.

## 6. Leave no trace

```bash
git restore -- src/kubernetes/services/telemetry/health/manifest.yaml \
  src/kubernetes/services/workspace/openknowledge/manifest.yaml
make diff
```

It ends with `no difference` again.

## What you now know

- A unit is one folder and one manifest, and a change is often one line.
- `make check` says whether it is allowed. `make diff` says what it does.
- What can be derived is derived, and what is unknown is refused.
- A flow is written twice, on purpose.

A real change continues with a pull request: a rehearsal on a throwaway cluster, a merge, a deploy, then
tests of the live platform. Read [Develop](../guides/develop.md) before you make one.
