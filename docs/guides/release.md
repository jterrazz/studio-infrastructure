# Release and undo

Merging to `main` puts the platform online. This page follows a change from the merge to the
proof, then shows how to take it back.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../_assets/ship-dark.webp"><img src="../_assets/ship-light.webp" width="640" alt="Rehearsed before it ships: a change is checked, rehearsed on a throwaway cluster, deployed, then the live platform is tested again"></picture></p>

## Merging is the release

```text
 Merge
   │
 Check      tests and rehearsal,
   │        side by side
 Images     those built here
   │
 Deploy     the platform
   │
 Publish    the chart
   │
 Verify     the live platform
```

In December 2026, most runs took 15 to 20 minutes. The rehearsal, which installs the change on
[a throwaway cluster](test.md#the-rehearsed-deploy), took about ten of them.

| You changed | What the merge does |
| --- | --- |
| Anything in `src/kubernetes/`, `ansible/`, `specs/` or `tools/`, the `Makefile`, `versions.yaml`, or a workflow that ships | deploys |
| A page in `docs/`, or a README | runs the tests, about five minutes, then stops |
| A role of the machine itself | deploys the rest. **You** then run `make deploy` on the cluster's Mac, because it restarts the connection CI arrives by |
| An application | nothing here. It [ships from its own repository](add-an-application.md#6-ship-it) |

[`plan.py`](../../tools/checks/plan.py) holds the exact list.

**Merge one change at a time.** Let the previous run finish first. GitHub keeps only one run
waiting, so a third merge cancels the second. If the third touches only pages, the second is
merged and never deployed.

**Never deploy from the Mac during a run.** Two upgrades of one release block it.

## Watch it

```sh
gh run list --workflow Main --limit 3
gh run watch <run-id>
```

If a run on `main` fails, one message arrives in `#alerts-warning`. Open the first red job.
Its place in the list says what is online:

| First red job | What is online |
| --- | --- |
| Any check, or Images | The old version. Nothing was touched. |
| Deploy | Perhaps a mix. Releases are installed one at a time, and the ones before the failure are new. If only the last step, **Host contract**, failed, all of it is new. |
| Publish | The new platform. Applications cannot use the new chart yet. |
| Verify | The new version. Treat it as live. |

**Nothing goes back by itself.** Look at the platform before you run anything again.

## How to verify it

A green run means that the new version answered from inside and outside the private network. It
does not mean that your change does what you wanted.

1. **Is it my commit?** The Deploy job prints the full commit hash at its checkout. Compare it
   with your merge.
2. **Is anything stuck?** On the cluster's Mac, this list must be empty:

   ```sh
   orb -m studio-infrastructure -u root \
     env KUBECONFIG=/etc/rancher/k3s/k3s.yaml helm list -A --failed --pending
   ```

3. **Is the platform healthy?** `make test VANTAGE=auto` passes, and
   `https://health.jterrazz.com/healthz` answers 200.
4. **Does it do what I wanted?** Open the tool or the page you changed.

## Undo a change

The way back is a **revert merged to `main`**. It is a release like any other: same tests, same
duration. Its rehearsal installs the bad version, then your revert on top, so the way back is
tried before it is used.

> [!WARNING]
> **Did the change upgrade or move a database?** Do not revert first. The old version may not
> read what the new one wrote. Start with [Back up and restore](back-up-and-restore.md).

1. **Check that there is something to undo**, with the table above. If a check failed, the old
   version is still online.
2. **Prepare the revert.**

   ```sh
   git fetch origin
   git switch --create undo-change origin/main
   git log --oneline -5
   git revert --no-edit <bad-commit>
   ```

   For a merge commit, add `-m 1`. For several commits, revert the newest first.
3. **Read `make diff`.** It should show your change backwards, and nothing else. If the
   rehearsal then fails on a field that cannot change,
   [an object must be recreated by hand](operate.md#objects-that-need-a-step-before-they-move).
4. **Merge it, then watch and verify** as above.
5. **Finish by hand** what the table below says a revert leaves behind.

**If CI itself is down**, `make deploy LAYER=platform` on the cluster's Mac runs the same deploy
from your checkout, without the tests. Make sure that no run is in progress, and merge the revert
all the same. `helm rollback` alone does not last: the next deploy installs `main` again.

### What a revert undoes, and what it leaves

| Your change | After the revert |
| --- | --- |
| A version, a setting, a network rule, a rule at Cloudflare's edge | Back as before |
| A dashboard or an alert rule | Back as before. Rules that no file holds are removed from Grafana |
| An image built here | The previous tag runs again |
| **Data** that a new version rewrote | **Still rewritten** |
| **A new tool** | **Still installed.** Uninstall its releases ([how](operate.md#objects-that-need-a-step-before-they-move)) |
| **A new application's place** | **Its namespace, and its right to deploy, stay.** [Remove them](../../src/kubernetes/policy/README.md#what-an-application-can-be-granted) |
| **A new public address** | **Its DNS records stay.** [Delete them](operate.md#remove-a-public-route) |
| **A role of the machine** | **Nothing moves until you run `make deploy`.** It sets what the files say. It does not remove what a deleted line had created |
| **A new chart version** | **It stays published, and its number is spent.** An application that uses it keeps it until its pin moves back |
| **A secret, or a setting in a console** | **Unchanged.** Git never held it |

Two orders matter:

- **You had tightened what an application may do**: revert here before you revert the
  applications. Otherwise the cluster refuses their older version.
- **A provider and its consumers changed together**: revert them together
  ([Rename a host](rename-a-host.md)).

An application is undone in its own repository, in the same way.

## Publish the chart

The chart is the engine that turns a manifest into Kubernetes objects. When its version is new,
the Publish job pushes it to the registry and tags the commit `manifest-v<version>`.

**A version is written once.** If the content changed and the number did not, the job fails. The
fingerprint covers the files and not the archive, so a date never changes it.

An application sees nothing until it ships again with the new version:

1. In [studio-actions](https://github.com/jterrazz/studio-actions), run
   `make pin-chart VERSION=<version>`.
2. In each application, move the pipeline to that commit. Its own CI then renders its manifest
   with the new chart.
3. Ship staging first, then prod.

[`make redeploy-apps`](repave-the-cluster.md#1-record-the-fleet) lists every application with its
exact release, and can ship them all again.

## Ship an image built here

A tool whose maker ships no image has an `image/Dockerfile` in its folder. The run builds it,
scans it and pushes it before the deploy.

Its tag, in the manifest, is `<upstream version>-<revision>`. A published tag is never rebuilt, so
**raise the revision** to ship a change to the Dockerfile.

## The workflows

| Workflow | Runs | Does |
| --- | --- | --- |
| **Check** | on a pull request, and first in Main | the tests, then the rehearsal if the change can move the platform |
| **Main** | on a push to `main` | Check, then Deploy if needed |
| **Deploy** | from Main, or by hand | images, platform, chart, Verify. By hand, it skips the tests |
| **Watch** | every day at 07:17 UTC, and as Verify | asks the live platform the same questions again |
| **Warn** | when the calling workflow fails on `main` | sends one message from the outermost run |

Every morning, Watch also compares the machine and the platform with this repository. When all
is well, it tells the outside monitor. If that sign stops coming, the monitor writes.

`renew_heartbeat` sends the sign from a manual run. Use it to replace a missed run, never to hide
a failed one.

## If it goes wrong

| What you see | Why | Do this |
| --- | --- | --- |
| Green, but the change is not live | its run was cancelled by a newer merge, or it touched only pages | run **Main** by hand. A manual run always deploys |
| A release is `pending-upgrade` | a deploy from the Mac crossed one from CI | let CI finish, then [sync that release](operate.md#a-failed-release-stays-failed) |
| A release is `failed`, and later deploys skip it | Helm compares with the failed version and sees no difference | [fix it, then sync](operate.md#a-failed-release-stays-failed) |
| Publish says the content differs | the chart changed, its version did not, or the number was already used | [raise it](develop.md#before-you-commit) |
| Deploy cannot log in to the registry | the registry is down, or its password is changing | [Rotate a credential](rotate-a-credential.md#2-rotate-the-registry-accounts). If `zot` is gone, `make deploy LAYER=platform` from the Mac |
| Deploy cannot join the private network | its GitHub identity changed | remove any `environment:` from the job: it changes that identity |
| Images refuses a tag | the tag does not start with the version the Dockerfile installs | correct one of them |
| Images stops at the scan | a critical flaw has a fix | take the fix and raise the revision, or justify an exception in `.trivyignore.yaml` |
| Only Verify's private network job is red | the runner lost its connection, or a route is late | read its step **Diagnose tailnet connectivity**, then run `make test VANTAGE=auto` from the Mac |

## Next

- [Test](test.md): what each check proves, and what nothing proves.
- [Operate](operate.md): start from a symptom.
