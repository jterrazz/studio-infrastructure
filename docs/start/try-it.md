# Try it

Write about twenty-five lines, run one command, and read the ten Kubernetes objects they
become. Nothing is deployed. You need Git and [Helm](https://helm.sh); these outputs come from
Helm 4.3.

## 1. Get the code

```sh
git clone https://github.com/jterrazz/studio-infrastructure.git
cd studio-infrastructure
```

## 2. Describe an application

A **manifest** says what an application is. Here is an invented one. Paste this whole block in
your terminal:

```sh
cat > my-app.yaml <<'EOF'
apiVersion: studio.jterrazz.com/v2
kind: Application
identity:
  name: my-app
  title: My app
  description: Serves the public site.

runtime:
  my-app:
    port: 3000
    resources: { cpu: 100m, memory: 256Mi }
    secrets: [API_KEY]
    mounts: { data: /data }
storage:
  data: { path: data, size: 1Gi }
health:
  probes: { my-app: { ready: /health } }

environments:
  prod:
    deploy: release
    connections:
      exposes:
        - { name: web, kind: http, to: [internet],
            host: my-app.jterrazz.com }
EOF
```

It listens on port 3000, needs one secret, keeps files in `/data`, and is open to the internet.

A real deploy also says which environment and which image. Play that part yourself:

```sh
cat > ctx.yaml <<'EOF'
context:
  environment: prod
  repository: my-app
  image: registry.example.com/my-app@sha256:0000000000000000000000000000000000000000000000000000000000000000
EOF
```

## 3. See what it becomes

```sh
helm template my-app src/kubernetes/charts/manifest \
  --namespace my-app-prod \
  -f my-app.yaml -f ctx.yaml > out.yaml
grep '^kind:' out.yaml
```

```text
kind: NetworkPolicy
kind: NetworkPolicy
kind: NetworkPolicy
kind: PersistentVolume
kind: PersistentVolumeClaim
kind: Service
kind: Deployment
kind: InfisicalSecret
kind: IngressRoute
kind: Record
```

| Object                    | What it does for `my-app`                                        |
| ------------------------- | ---------------------------------------------------------------- |
| **NetworkPolicy**, first  | Closes everything, in both directions                            |
| **NetworkPolicy**, second | Lets it look up names                                            |
| **NetworkPolicy**, third  | Lets in the web door and the health checker, on port 3000        |
| **PersistentVolume**      | Points at a folder that outlives the application                 |
| **PersistentVolumeClaim** | Reserves that folder for it                                      |
| **Service**               | Gives it a stable name inside the cluster                        |
| **Deployment**            | Runs the image, without root, with a memory limit                |
| **InfisicalSecret**       | Fetches its secrets, from its own folder in the vault            |
| **IngressRoute**          | Answers for `my-app.jterrazz.com`, on the public entrance        |
| **Record**                | Tells the platform what it is and how to check it                |

Open `out.yaml` and look for `readOnlyRootFilesystem`. You never asked for it. Every application gets it.

## 4. Make a typing mistake

`--set` changes one value for one run. Misspell `memory`:

```sh
helm template my-app src/kubernetes/charts/manifest \
  --namespace my-app-prod -f my-app.yaml -f ctx.yaml \
  --set runtime.my-app.resources.memroy=256Mi
```

```text
Error: values don't meet the specifications of the schema(s)
- at '/runtime/my-app/resources': additional properties 'memroy' not allowed
```

(Shortened.) A chart without a schema would ignore that word in silence. Here it stops the build, long
before the night when the memory was needed.

## 5. Call a service that does not know you

Kaneo is one of the tools, a task board. Ask to talk to it:

```sh
helm template my-app src/kubernetes/charts/manifest \
  --namespace my-app-prod -f my-app.yaml -f ctx.yaml \
  --set 'environments.prod.connections.consumes={kaneo}'
```

```text
my-app consumes "kaneo", but kaneo exposes nothing to it;
a flow takes both sides (add my-app to an `exposes ... to:` of kaneo)
```

(Shortened.) A connection exists only when both sides name each other. Now replace `kaneo` with
`telemetry`, which accepts every application. The command passes, and the output gains the
address to send logs to, with the right to reach it.

## What you cannot do yet

- **Reuse it freely.** No licence is declared yet. Read it and learn from it, and ask before you
  copy the code.
- **Install the chart from a public address.** It is published only to a private registry. Your
  clone holds its source, which is what you just ran.
- **Run it on your own cluster as it is.** The output expects this platform's operators, vault
  and folders.

Delete `my-app.yaml`, `ctx.yaml` and `out.yaml` when you are done.

## Next

- [How it works](../concepts/architecture.md): what happens to these objects on the real machine.
- [The manifest, key by key](../../src/kubernetes/charts/manifest/README.md): everything the file can say.
