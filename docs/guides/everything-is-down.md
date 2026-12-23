# Everything is down

Five questions, from the outside in. Stop at the first bad answer and fix that one.
Nothing here deletes data.

```text
 visitor
    │
 Cloudflare            1. really down?
    │
 the Mac               2. reachable?
    │
 virtual machine       3. running?
    │
 tunnel                4. connected?
    │
 the sites
```

The first two work from a phone. The others need a terminal on the cluster's Mac, but
not the private network.

## 1. Is it really down?

Open `https://health.jterrazz.com/healthz` on mobile data, so your own network is not the
suspect. From a terminal:

```bash
curl -i https://health.jterrazz.com/healthz
```

| Answer | Meaning | Go to |
| --- | --- | --- |
| `200`, `"status":"ok"` | no critical check fails. One site can still be down | [one site fails](operate.md#one-unit-fails) |
| `503`, `failing` | the way in works, a critical check fails | [one unit fails](operate.md#one-unit-fails) |
| `503`, `stale` or no date | the way in works, the prober has no result | [match the symptom](operate.md#match-the-symptom) |
| `429` | you asked too often | wait a minute, ask again |
| **nothing, or a Cloudflare error such as `530`** | the outage is real | step 2 |

## 2. Is the Mac reachable?

Open the Tailscale app, or run this on any computer of the private network:

```bash
tailscale status
```

| You see | Do |
| --- | --- |
| **Good:** the Mac and `studio-infrastructure` are both online | go to step 4 |
| The Mac is online, `studio-infrastructure` is offline | go to step 3 |
| The Mac is offline | go to it. Check its power, then the router. Turn it on, sign in, then step 3 |

If every machine in that place is offline, suspect the power or the internet line. A drop
in voltage once stopped everything for 22 minutes.

## 3. Is the virtual machine running?

On the Mac:

```bash
orb list
```

| `studio-infrastructure` is | Do |
| --- | --- |
| **Good:** `running` | check Kubernetes, below |
| `stopped` | start it, below |
| **not in the list** | stop here. The data is on the Mac's disk, outside the machine. Follow [Repave the cluster](repave-the-cluster.md) |

Start it:

```bash
orb start studio-infrastructure
```

Then ask whether Kubernetes runs inside:

```bash
orb -m studio-infrastructure -u root systemctl is-active k3s
```

- **Good:** `active`. Give the pods a few minutes and ask step 1 again. Still down: step 4.
- **Normal, for 2 to 4 minutes:** `inactive` on the first Sunday of the month, from 03:30
  UTC. The monthly snapshot stops everything. Wait.
- **Bad:** `inactive` at any other time, or `failed`. Start it, and read why it stopped:

  ```bash
  orb -m studio-infrastructure -u root systemctl start k3s
  orb -m studio-infrastructure -u root journalctl -u k3s -n 50
  ```

## 4. Is the tunnel connected?

```bash
orb -m studio-infrastructure -u root \
  kubectl logs -n networking-cloudflared deploy/cloudflared --tail=30
```

- **Good:** recent lines say `Registered`. The tunnel is up, so look at Traefik, which
  receives its requests:

  ```bash
  orb -m studio-infrastructure -u root \
    kubectl get pod -n kube-system -l app.kubernetes.io/name=traefik
  ```

  It must be `Running` and ready, `1/1`.
- **Bad:** errors, and no new `Registered`. The machine cannot reach Cloudflare on port
  7844. Check the internet line, then [Cloudflare's status](https://www.cloudflarestatus.com).
  Restarting the pod repairs neither.
- **No log, because the pod is not running.** List what is stuck:

  ```bash
  orb -m studio-infrastructure -u root kubectl get pod -A | grep -vE 'Running|Completed'
  ```

  `ImagePullBackOff` everywhere often means that the machine left the private network. Look,
  and sign it in again if it says `Logged out`:

  ```bash
  orb -m studio-infrastructure -u root tailscale status
  orb -m studio-infrastructure -u root systemctl start tailscale-autoauth.service
  ```

## 5. None of that?

Do not rebuild, and do not delete anything to try. Write down the time and what you saw,
then pick one:

| What you see | Read |
| --- | --- |
| Pods run, but something else is wrong | [Match the symptom](operate.md#match-the-symptom) |
| Pods cannot resolve names | [DNS on the node](operate.md#dns-on-the-node) |
| The data or its folder looks wrong | [Emergency access](emergency-access.md#2-keep-what-still-works), before anything restarts |
| The machine is damaged beyond repair | [Repave the cluster](repave-the-cluster.md) |

## It is back

1. The address of step 1 answers `200` with `"status":"ok"`, twice, a few minutes apart.
   Just after a start, `stale` is normal.
2. Better Stack says it recovered.
3. In the morning, [take the three readings](operate.md#take-the-three-readings), and check
   that the newest export restores: `make restore-test`.

## Next

- [Operate](operate.md): the site is back, but one thing still fails.
- [Stories](../concepts/stories.md): earlier failures, and what each one changed.
