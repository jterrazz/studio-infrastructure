# CI runners

A private job gets a disposable VM on the agents' Mac. Between jobs the
GitHub runner list can be empty. Every minute the metrics LaunchAgent reads
the runner service's repository list, its switches, its local events and
GitHub's repository runners API through the same local client.

Studio OS shows the most recent busy or finish event in UTC. A busy guest
takes precedence. Online means the service has a PID, the switch exists
and either a guest is online or none is registered. It cannot prove a new
VM will boot. An API error means unknown. A snapshot expires after three
minutes. Fifteen minutes of unavailable capacity warrants a warning through
the Grafana relay, including when the Mac itself stops reporting.

## Monthly allowance

The [user usage report](https://docs.github.com/en/rest/billing/usage#get-billing-usage-report-for-a-user)
takes a separate fine-grained token with the account permission Plan read.
The exporter requests the current UTC year and month. Only Actions rows
measured in minutes count. The raw total and gross compute at the
[standard Linux rate](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
of USD 0.006 per minute answer different questions. The latter drives the
80% warning. The default Free allowance is USD 12 or 2,000 Linux minutes.
Set `included-minutes` in the runner directory to 3000 for Pro.
The extra budget of €0 is the founder's policy. The report cannot certify
the spending limit in GitHub settings. Missing authorization omits usage
and leaves the runner rows visible.

## Path and recovery

The Mac sends one bounded JSON document over SSH to the node. The
`studio-ci-metrics` system account accepts one restricted key. Its forced
command validates names and numbers, timestamps the snapshot and replaces
one file atomically. Node-exporter's read-only textfile mount already feeds
VictoriaMetrics. Neither GitHub credential leaves the Mac for the node.
Only the public half of the transport key belongs in the platform hook.

After [runner setup](../guides/operate.md#ci-runners), create an Ed25519
key at `~/.config/studio-ci-runner/metrics` and deploy its public half in
`src/kubernetes/host/hooks/converge.yml`. Run `python3 tools/ci/install.py`
on the Mac. It pins the inventory host key and loads the metrics agent.
Check `launchctl list com.jterrazz.studio-ci-metrics` for exit status zero.
The optional `billing-token` file must be owned by this user with mode 0600.
Confirm a current reading in Studio OS and both panels in Host → Node.
Remove the agent and its authorization together when retiring the Mac.
