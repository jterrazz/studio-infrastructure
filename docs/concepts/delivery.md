# Delivery

A change reaches production by one of two roads. The platform is deployed by
this repository when `main` changes. An application is deployed by its own
repository, with a chart published from here. No controller watches git.

> **Change** · **Delivery** · [The boundary](boundary.md) ·
> [Sharing](sharing.md)

## Why two roads

The platform must be able to change a service without asking seven
repositories. An application must be able to ship ten times a day without a
commit here. The published chart is the hinge: the platform versions a
contract, and each application adopts a version when it is ready.

## Road one: the platform

```mermaid
flowchart LR
  pr["Pull request"] --> check["Check<br/>the tree, then a rehearsal<br/>on a throwaway cluster"]
  check --> merge["Merge"]
  merge --> again["Check"]
  again --> deploy["Deploy<br/>images, then the helmfile"]
  deploy --> publish["Publish<br/>the chart"]
  publish --> verify["Verify<br/>the live platform"]
```

- **Check** lints, tests and renders everything. If the change can move the
  platform, it also deploys the current `main` to a disposable cluster, then the
  change on top of it
  ([ADR-021](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)).
- **Deploy** runs Ansible's platform playbook, which runs the helmfile on the
  node. A change to the manual alone deploys nothing.
- **Publish** pushes the chart if its version is new. A version is written
  once, and its digest is recorded here.
- **Verify** questions the live platform twice, from the tailnet and from the
  internet, since neither can prove what the other sees
  ([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)).
  The same tests run every morning, as **Watch**.

It is one pipeline for one commit. When the deploy was a separate workflow, a
run once displayed one commit and deployed another, and a security fix stayed
undeployed until someone compared the two.

A change to the machine itself (`host.yml`) is the exception: it is applied
from the Mac ([The node](node.md#two-playbooks-two-owners)).

## Road two: an application

```mermaid
flowchart LR
  push["Push to main,<br/>or a version tag"] --> render["Render the manifest<br/>with the pinned chart"]
  render --> build["Build, scan<br/>and sign the image"]
  build --> deploy["Deploy<br/>as the repository's identity"]
  deploy --> adm["Admission<br/>may it write this?"]
  adm --> verify["Verify<br/>its routes answer"]
```

The repository holds its manifest and calls the shared pipelines of
[studio-actions](https://github.com/jterrazz/studio-actions). Each environment
says when it ships: `deploy: push` on every push to `main`, `deploy: release`
on a version tag. What each side owes the other is
[the deploy contract](../reference/deploy-contract.md).

## What a chart version carries

More than templates: the manifest's schema, the naming patterns, the catalog
of services and the platform's grants. Everything an application must read
the same way as the platform travels in that one package.

studio-actions pins its version **and** its digest, and refuses a mismatch. So a
chart change here never breaks an application's build. The failure, if any,
comes when the pin moves, in a pull request where someone is looking. Hostnames
are the exception: a build reads their grants on `main`, so removing one stops
the application's next deploy.

## Where jobs run

Public repositories use GitHub's runners. Private ones use disposable virtual
machines on the agents' Mac, when their `STUDIO_RUNNER` variable says so: one
per job, with no access to that Mac's files, deleted afterwards. A public
repository never gets one, because a stranger's pull request can change the job
it runs. Nor do they run on the production node: a build needs privileged
Docker, and would compete with the products ([CI
runners](../reference/ci-runners.md)).

## What was rejected

- **GitOps.** An always-on controller with rights over the whole cluster, to
  replace one command.
- **Deploying applications from here.** Every release would wait for this
  repository, which would have to list them all.
- **A floating version**, of the chart or of a tool. Something would break on a
  day nobody chose
  ([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).

## What can go wrong

- **Two deploys cross.** One from the Mac during one from CI leaves a release
  stuck. Look at the pipeline first.
- **A green pipeline deployed nothing.** The plan found no platform change, or
  the run was for another commit. The deploy's log names the commit it
  checked out.
- **A provider moves without its consumer.** Change both in one window
  ([Rename a host](../guides/rename-a-host.md)).

In practice: [Develop](../guides/develop.md), [Test](../guides/test.md),
[Release](../guides/release.md). Each job is described in
[CI](../reference/ci.md).
