# What runs here

Three public products, about twenty tools behind them, and three small programs of our own. One
Mac mini serves the lot.

## The products you can visit

- **[SigNews](https://sig.news)** groups world events and breaks them into dated facts: what
  was reported, when and where. AI writes it, and it is in alpha. A website and an API, which
  the mobile app calls too.
- **[jterrazz.com](https://jterrazz.com)** is the founder's site: essays, practical guides
  and experiments on AI and software.
- **[spwn.sh](https://spwn.sh)** presents Spwn, open-source software to create and manage the
  machines your AI agents work on. Only its site is served from here.

## The tools, by what they bring

Other people's software, run as it ships wherever possible. Each name opens its page.

### A way in

- **[cloudflared](../../src/kubernetes/services/networking/cloudflared/README.md)** opens a
  tunnel to Cloudflare for visitors. Chosen over an open port on a home connection
  ([why](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).
- **[Traefik](../../src/kubernetes/services/networking/traefik/README.md)** hands each request
  to the right program. It comes with k3s, and replacing it buys nothing on one machine.
- **[external-dns](../../src/kubernetes/services/networking/external-dns/README.md)** writes the
  DNS record of each public site. Names were typed by hand before, and drifted
  ([why](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- **[cert-manager](../../src/kubernetes/services/networking/cert-manager/README.md)** renews the
  certificates of private sites. It proves ownership through DNS, because no outsider can open
  those sites ([why](../decisions/001-certificates-are-issued-over-dns-01.md)).

### Models, tools and agents

- **[cli-proxy-api](../../src/kubernetes/services/ai/cli-proxy-api/README.md)** is the gateway
  applications use to call an AI model. One login to manage, not a key per application.
- **[agentgateway](../../src/kubernetes/services/ai/agentgateway/README.md)** lets AI assistants
  use tools, and decides who may call what. Chosen over ToolHive, which needed an operator and
  14 resource types
  ([why](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).
- **[Paperclip](../../src/kubernetes/services/ai/paperclip/README.md)** is where the founder
  directs the agents: who owns a task, and what runs on a schedule.

### A place to plan and write

- **[Kaneo](../../src/kubernetes/services/workspace/kaneo/README.md)** holds the boards and
  tasks. One small image, one database.
- **[OpenKnowledge](../../src/kubernetes/services/workspace/openknowledge/README.md)** is the
  shared wiki. People get an editor, agents get tools, and the pages stay plain files in git.

### Eyes on everything

- **[Grafana](../../src/kubernetes/services/telemetry/grafana/README.md)** draws the dashboards
  and evaluates the alerts. One machine does not need a second alert engine.
- **[VictoriaMetrics](../../src/kubernetes/services/telemetry/victoria-metrics/README.md)**,
  **[VictoriaLogs](../../src/kubernetes/services/telemetry/victoria-logs/README.md)** and
  **[VictoriaTraces](../../src/kubernetes/services/telemetry/victoria-traces/README.md)** store
  the measures, the logs and the path of each request. One family, chosen over Prometheus, Loki
  and Tempo to have fewer moving parts
  ([why](../decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
- **[OpenTelemetry Collector](../../src/kubernetes/services/telemetry/otel-collector/README.md)**
  is the one address applications send to, so a store can change without touching them.
- **[node-logs](../../src/kubernetes/services/agents/node-logs/README.md)** and
  **[node-exporter](../../src/kubernetes/services/agents/node-exporter/README.md)** read the
  machine itself. They are kept apart because only they may touch it.
- **[kube-state-metrics](../../src/kubernetes/services/telemetry/kube-state-metrics/README.md)**
  tells what was asked of the cluster and what it really has.
- **[health](../../src/kubernetes/services/telemetry/health/README.md)** gives one public answer,
  [health.jterrazz.com/healthz](https://health.jterrazz.com/healthz), so that a monitor
  elsewhere can notice when the Mac is gone.

### The rest of the workshop

- **[OpenPanel](../../src/kubernetes/services/analytics/openpanel/README.md)** counts what is
  read on the sites. A hosted product would take the visitors' events elsewhere.
- **[Infisical](../../src/kubernetes/services/secrets/infisical/README.md)** keeps the secrets in
  a hosted vault, and its operator brings them in. Chosen over encrypted files in git, whose
  history would keep every old value.
- **[Zot](../../src/kubernetes/services/registry/zot/README.md)** stores the container images. It
  replaced a registry that never deleted anything
  ([why](../decisions/014-the-registry-collects-its-own-garbage.md)).

## Three programs of our own

The founder's own code, for what the tools do not do:

- **studio-prober** asks every service whether it is well, every minute.
- **[studio-alerts](https://github.com/jterrazz/studio-alerts)** keeps one Slack message per
  problem, up to date until it is solved. Grafana cannot edit a message it has sent
  ([why](../decisions/028-an-alert-is-one-slack-message-that-resolves-in-place.md)).
- **Studio OS** shows the founder all of this on one screen.

## Two Macs

```text
 Mac mini             Another Mac
 ┌─────────────────┐  ┌───────────────┐
 │ Linux VM        │  │ Linux VM      │
 │  products       │  │  AI agents    │
 │  tools          │  │               │
 │                 │  │ CI runners    │
 │ Disk            │  └───────────────┘
 │  data, backups  │
 └─────────────────┘
```

The agents and the private builds run on their own Mac, so a heavy build takes nothing from a
visitor.

## Next

- [Try it](try-it.md): see what the platform makes of one file.
- [How it works](../concepts/architecture.md): follow a visitor, a change and a failure.
