# Check the edge

For the operator changing [edge
security](../concepts/networking.md#what-the-edge-filters) or investigating a
blocked request. Read the [policy](../../src/kubernetes/policy/cloudflare.yaml)
before editing a rule.

## Prepare the account

The founder stores the account token `studio-security` as
`CLOUDFLARE_SECURITY_TOKEN` in the infrastructure project's production host
folder. Limit Zone Read, Zone WAF Edit and Zone Firewall Services Edit to the
listed zones. The controller uses it only for the edge. A forbidden account
operation needs a founder review of the [IP Access Rules
permissions](https://developers.cloudflare.com/api/firewall/access-rules/methods/delete/).
Never substitute a DNS token.

The founder keeps Access default deny. Before considering a private edge
route, configure the identity provider and require identity and MFA for
both private wildcards. Verify that an anonymous request and a login
without MFA fail. Leave both wildcards unpublished.

## Review a change

Edit the policy in a branch. Free permits one rate rule per zone with a
ten second period and a ten second block. Check the
[plan limits](https://developers.cloudflare.com/waf/rate-limiting-rules/)
before changing the expression. Review the impact on shared client IPs.

Run `make check`. With the deploy identity on the controller, preview the
full replacement and the account exemptions that would disappear.

```bash
cd src/ansible
ansible-playbook playbooks/platform.yml --tags controller_edge --check --diff
```

Check every deletion. A missing phase appears as an addition. A permission
error must stop the run. Merge through [Release](release.md). If a change
blocks ordinary traffic, revert the policy in Git and deploy the revert.

## Prove it

Repeat the preview. The edge task must report no change. Watch checks
private hosts through each public zone. To test a single front door,
keep the public TLS name and substitute a private Host header.

```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://jterrazz.com/ \
  -H 'Host: grafana.internal.jterrazz.com'
```

Expect 403. From a dedicated external address send a bounded burst of
empty POSTs to an unused path above the threshold in one period. Stop on
429, wait out the block and check that each public apex returns 200.
Never run this probe from an address shared by production clients.
