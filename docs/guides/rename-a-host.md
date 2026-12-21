# Rename a host

How to change a hostname that clients already call, without breaking one: serve
both names, move every client, then remove the old name.

> Before: [Names](../concepts/names.md). Next: [Release](release.md).

## First, should it be renamed?

[Some hosts keep an odd name on purpose](../concepts/names.md#the-exceptions). Never
rename the registry, or a host compiled into a mobile build that people still use.

If you control every client and can move them all at the same moment, one
coordinated change is enough, without a transition. The gateways moved that way on
18 December 2026. Step 1 still applies.

## Why serve both names

- **A plain rename breaks** any client that does not move in the same second. On 15
  December 2026, an application called a name that no longer existed for three
  hours.
- **A redirect does not help a program.** A client that sends a `POST` with a
  credential does not follow it. Keep redirects for pages people open.

```mermaid
flowchart LR
  A["Deploy 1<br/>add a twin<br/>for the old name"] --> B["Deploy 2<br/>move the original<br/>to the new name"]
  B --> C["Move every client"]
  C --> E["Deploy 3<br/>remove the twin"]
```

## 1. List every client

Write down who calls the host before you touch a manifest.

- **In the repositories**: search each for the host, and for the variable that
  carries it.
- **Outside**: agents' MCP configurations (`~/.claude.json` and others), developer
  settings, agent briefs in Paperclip, links in manifests, bookmarks.

## 2. Add a twin for the old name

In the unit's manifest, add a second entry for the **old** host, named
`retired-<old label>`:

```yaml
connections:
  exposes:
    - { name: web, kind: http, host: old.internal.jterrazz.com, to: [tailnet] }
    - name: retired-old
      kind: http
      host: old.internal.jterrazz.com
      to: [tailnet]
      smoke: false        # our own checks must not count as clients
```

For a private host, add the twin to `src/kubernetes/policy/private-routes.yaml` in the same
change: the live tests require one entry per private route.

Deploy this alone. Nothing changes for a client. Doing steps 2 and 3 together costs
about two seconds of 404 on the old name.

## 3. Move the original to the new name

Change the `host` of the original entry and deploy. Both names now answer.

- If it is an application's host, grant the new name first, in
  `src/kubernetes/policy/applications.yaml`. Keep the old one until step 6.
- If it is private, its line in `private-routes.yaml` stays, since it names the route and not the
  host.

## 4. Move what the name carries

- **A variable injected by a contract.** Inject the old and the new one while
  consumers move. This takes a new chart version.
- **A token made for that name.** Change the accepted audience and renew each
  client's token together.
- **A provider and its consumer** always change in the same window.

## 5. Move the clients, then look for others

Update each client of step 1 and try it. Then look for one you missed. In Grafana's
Explore, with VictoriaLogs, over seven days:

```text
{k8s.namespace.name="kube-system"} KubernetesIngressRouteName:~"-retired-"
| stats by (KubernetesIngressRouteNamespace, RequestHost) count() requests, max(_time) last_request
```

`last_request` must stop advancing. Before you trust silence, check that logs are
still arriving.

## 6. Remove the twin

Delete the `retired-*` entry, its host grant and its private-route line. For a public
host, [delete its DNS records by hand](operate.md#remove-a-public-route).

## Prove it

- The new name answers, and `make test VANTAGE=auto` passes.
- The old private name answers 404, or the old public one no longer resolves.
- `make diff` shows one route removed, and nothing else.
- A search of the repositories finds the old name nowhere.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The old name gives 404 for a moment | steps 2 and 3 were one deploy | harmless; split them next time |
| An application cannot render the new variable | its pinned chart is too old | move its pin first |
| An MCP client gets 401 on the new name | its token was made for the old one | mint a new one |
| The old name still gets requests | a client is not on the list | search the unit's own logs for that host |
