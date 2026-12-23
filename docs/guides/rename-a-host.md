# Rename a host

Change an address that programs already call, without breaking one of them: serve both names, move
every caller, then remove the old name.

```text
 deploy 1   old + a twin of old
 deploy 2   new + the twin of old
            move every caller
 deploy 3   new
```

**A plain rename breaks** whoever does not move in the same second. In December 2026, an
application called a name that no longer existed for three hours.

**A redirect does not save a program.** Many do not follow one when they send a `POST` with a
credential. Keep redirects for pages people open.

## Should it be renamed?

[Some odd names stay on purpose](../../src/kubernetes/README.md#the-exceptions). Never rename the
registry, or an address inside a mobile application that people still use.

If you control every caller and can move them all at once, do step 1, then one deploy.

## 1. List every caller

- **In the repositories**: search each for the address, and for the variable that carries it.
- **Outside**: the settings of people's and agents' tools, links, bookmarks.

You should end with a list you can tick off.

## 2. Add a twin for the old name

In the unit's manifest, add a second entry for the **old** address, named `retired-<old label>`:

```yaml
connections:
  exposes:
    - { name: web, kind: http, host: old.internal.jterrazz.com, to: [tailnet] }
    - name: retired-old
      kind: http
      host: old.internal.jterrazz.com
      to: [tailnet]
      smoke: false        # our own checks must not count as callers
```

For a private address, also add the twin to `src/kubernetes/policy/private-routes.yaml`.

Deploy this alone. Nothing changes for a caller. Done together with step 3, the old name would
answer 404 for a moment.

## 3. Move the original to the new name

Change the `host` of the original entry, then deploy. **Both names now answer.**

For an application, first grant the new name in `src/kubernetes/policy/applications.yaml`. Keep the
old one until step 6.

## 4. Move what the name carries

- **A variable the platform injects**: provide the old and the new one while callers move. This takes
  a new [chart version](develop.md#before-you-commit).
- **A token made for that name**: change the audience the service accepts, and renew each caller's
  token, at the same time.

## 5. Move the clients, then look for others

Update each caller of step 1 and try it. Then look for one you missed. In Grafana's Explore, with
VictoriaLogs, over seven days:

```text
{k8s.namespace.name="kube-system"} KubernetesIngressRouteName:~"-retired-"
| stats by (KubernetesIngressRouteNamespace, RequestHost) count() requests, max(_time) last_request
```

`last_request` must stop moving. Before you trust that silence, check that other logs still arrive.

## 6. Remove the twin

Delete the `retired-*` entry, its grant and its private-route line. For a public address,
[delete its DNS records by hand](operate.md#remove-a-public-route).

You should see:

- `make diff` removes one route, and nothing else;
- the new name answers, and `make test VANTAGE=auto` passes;
- the old private name answers 404, or the old public one no longer resolves;
- no repository contains the old name.

## If it goes wrong

| What you see | Why | Do this |
| --- | --- | --- |
| The old name gives 404 for a moment | steps 2 and 3 were one deploy | nothing. Split them next time |
| An application cannot render the new variable | its chart version is too old | move its version first |
| An MCP client gets 401 on the new name | its token was made for the old one | make a new token |
| The old name still gets requests | a caller is not on the list | search the unit's own logs for that address |

## Next

- [Release](release.md): how each of these steps goes online.
- [Run a migration window](run-a-migration-window.md): when the move also takes something down.
