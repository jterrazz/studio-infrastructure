# Add an application

From a repository with some code to a live address, in seven steps. After that, the
application ships by itself: this repository only gives it a place.

**What you need**: write access to both repositories, a shell on the cluster's Mac, and the
maintainer for step 5. Without them, [Try it](../start/try-it.md) shows on your own computer what
the platform makes of a manifest.

For someone else's software,
[add a service](../../src/kubernetes/services/README.md#add-a-service) instead.

```text
 your repository      this repository
       │                    │
 1. manifest                │
 2. image, pipeline         │
       │              3. grant a place
       │              4. create its disk
       │                 then merge
 5. secrets, environment    │
       │                    │
 6. ship ─────► cluster ◄───┘
                   │
         7. look at it
```

The example is `my-app`, a public site at `my-app.jterrazz.com`.

## 1. Describe it

In the application's repository, write `.infrastructure/manifest.yaml`:

```yaml
apiVersion: studio.jterrazz.com/v2
kind: Application
identity: { name: my-app, title: My app, description: Serves the public site. }

runtime:
  my-app: { port: 3000, resources: { cpu: 100m, memory: 256Mi } }

health:
  probes: { my-app: { ready: /health } }

environments:
  prod:
    deploy: release
    connections:
      exposes:
        - { name: web, kind: http, host: my-app.jterrazz.com, to: [internet] }
```

- **The name is the repository's name**, `<brand>-<role>`, such as `signews-api`. It also
  names the image, the namespace and the secrets folder.
- **`deploy: release`** ships on a `v*` tag. `deploy: push` ships on every push to `main`.
- **Every other key** is in [the manifest](../../src/kubernetes/charts/manifest/README.md).

If it keeps data, **merge these keys into the file above**. `path: .` means its own directory:

```yaml
storage:
  data: { size: 1Gi, path: . }
runtime:
  my-app:
    port: 3000
    resources: { cpu: 100m, memory: 256Mi }
    mounts: { data: /data }
```

**You should see**: the file render on your computer, with the commands of
[Try it](../start/try-it.md).

## 2. Give it an image and a pipeline

1. **Write a `Dockerfile`** ([Build an image](build-an-image.md)).
2. **Provide `make build`, `make lint` and `make test`**, in any language. The pipeline runs
   them.
3. **Add `.github/workflows/deploy.yaml`, under that exact name.** The cluster refuses any
   other caller.

   ```yaml
   name: Deploy
   on:
     push:
       branches: [main]
       tags: ["v*"]
   jobs:
     deploy:
       permissions: { contents: read, id-token: write }
       uses: jterrazz/studio-actions/.github/workflows/deploy.yaml@<full-commit-sha>
       with: { image-name: my-app }
   ```

   It holds no secret: GitHub vouches for the job. The
   [shared pipeline's guide](https://github.com/jterrazz/studio-actions/blob/main/docs/guides/wire-a-repository.md)
   has the complete file, with a weekly rebuild.
4. **Write a README with an `## Alerts` section.** Its alerts link there. A public address gets
   one check for free, named after the connection: here, `web`.

Keep this on a branch until step 6.

**You should see**: `make build`, `make lint` and `make test` pass.

## 3. Grant it a place

On a branch of this repository, add one entry to `src/kubernetes/policy/applications.yaml`:

```yaml
applications:
  my-app:
    instances: {prod: release}
    routes:
      prod:
        tunnel: [my-app.jterrazz.com]
```

Each line is a permission. `instances` repeats the manifest's `deploy`, and `routes` lists the
only addresses it may answer for.

> [!IMPORTANT]
> **Does it keep data?** Add `quota: {persistentvolumeclaims: "1"}`, with the number of
> volumes. The default is zero, and the cluster then refuses the volume.

Three cases need another line:

| Your application | Also write |
| --- | --- |
| requests more than 512Mi of memory, or has limits above 1Gi, all pods together | a `quota` for `requests.memory` and `limits.memory` ([what can be granted](../../src/kubernetes/policy/README.md#what-an-application-can-be-granted)) |
| has a private address | the address under `websecure`, not `tunnel`, and a line in `policy/private-routes.yaml`: what it answers to someone without access |
| calls a service, such as `cli-proxy-api` | its name in that service's `to`, in a [new chart version](develop.md#before-you-commit) that the application then uses. `telemetry` alone needs none of this |

A rolling update runs the old and the new version together, so count the memory twice.
The limit is twice the request unless the manifest says otherwise.

**You should see**: `make check` pass. Do not merge yet if the application keeps data.

## 4. Create its disk, if it keeps data

A deploy never creates a data directory. If one is missing, it stops, because an empty disk in
place of a full one is how data gets lost. So a person creates it, once.

**Do this before you merge step 3**, once for each environment that keeps data. The merge creates the application's namespace, and from
then on the command below only checks. On the cluster's Mac, from the branch of step 3:

```sh
make volumes APP=my-app ENVIRONMENT=prod \
  MANIFEST=../my-app/.infrastructure/manifest.yaml
```

**You should see**: one line per volume, `Created applications/my-app/prod/data`.

- **`Verified`** means that it already existed.
- **`No such file or directory`** means that the environment exists and its directory does
  not. For an application that already ran, data is missing: stop, and look at the
  [backups](back-up-and-restore.md). Never use this command to repair or rename.

Then merge step 3 and [follow the deploy](release.md#watch-it).

**You should see**: the new namespace, from the cluster's Mac:

```sh
orb -m studio-infrastructure -u root kubectl get namespace my-app-prod
```

## 5. Create its secrets and its environment

These live in consoles, so the maintainer does them.

- **Infisical**, where secrets are kept: a folder `/applications/my-app` in the project
  `studio-infrastructure`, with the keys the manifest names. Do it in each environment.
- **GitHub**, in the application's repository: one environment per environment of the
  manifest, with the same name, here `prod`. Allow `main`, and `v*` tags for a release.
  Do this before the first deploy: GitHub creates a missing environment without any rule, and
  then any branch could deploy.

**You should see**: `prod` in the repository's settings, with its allowed branches and tags.

## 6. Ship it

Merge the application's branch. For `deploy: release`, also push a tag:

```sh
git tag v1.0.0
git push origin v1.0.0
```

The pipeline checks the manifest first, so a mistake there costs no build. It then tests,
builds and scans the image, signs what it built, and installs it.

**You should see**: the Deploy run green to the end of Verify.

## 7. Look at it

```sh
curl -sS -o /dev/null -w '%{http_code}\n' https://my-app.jterrazz.com/health
```

**You should see**: `200`. The DNS record is written during the first deploy, so give a new
name a moment. Then:

- Studio OS, a private dashboard, shows the application with its checks green.
- `make test VANTAGE=auto` passes here, its address included.
- A public site also gets an
  [outside monitor](../reference/outside.md#better-stack), added by hand. It still works when the Mac does not.
- For a database, read the next [nightly export](back-up-and-restore.md) and check that it is
  in it.

An application with a volume stops for a moment at each deploy: the old version closes its files
before the new one opens them.

## The image

It starts the application and does nothing else: no shell, no root, no migration in the start
command. [Build an image](build-an-image.md) has the template, the reasons and the traps.

## If it goes wrong

| What you see | Why | Do this |
| --- | --- | --- |
| The pipeline refuses an address before it builds | it is not granted on `main` here | step 3, then merge |
| `exceeded quota`, on `persistentvolumeclaims` | no volume is granted | add the `quota` of step 3 |
| The pod waits for its volume | the directory does not exist | step 4 |
| `make volumes` finds no such directory, for a brand new application | step 3 was merged first, so its namespace exists | the maintainer checks that the namespace is empty and that no volume points there, and deletes it. Then step 4, then run **Main** by hand to create it again |
| `consumes` fails to render | the service does not name the application, or the chart version is too old | step 3, last row |
| `InfisicalSecret` is not `Ready` | the folder is missing in that environment | step 5. Staging and prod are separate |
| CI cannot join the private network | that branch or tag is not allowed | ship from `main` or a `v*` tag |
| The cluster denies the deploy | the release holds something the manifest would not produce | read the rule it names. Never widen a rule to pass |
| The chart is refused for its digest | its version and digest do not match | correct the pin. A published version never changes |
| A renamed application starts empty | a new name is a second application | move its data first, then remove the old one |

## Next

- [Add an alert](add-an-alert.md): say what healthy means for this application.
- [Security](../concepts/security.md): what the platform refuses, and why.
