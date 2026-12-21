# Check the edge

How to change the rules Cloudflare applies before a request reaches the cluster, or
to find out why it blocked one. The rules are one file,
[`policy/cloudflare.yaml`](../../src/kubernetes/policy/cloudflare.yaml), and each
platform deploy rewrites them.

> Before: [Networking](../concepts/networking.md#what-the-edge-filters). Next:
> [Release](release.md).

## What you need

The deploy reads the account token `studio-security`, stored in Infisical as
`CLOUDFLARE_SECURITY_TOKEN` under `/host`
([its rights](../reference/outside.md#cloudflare)). If an account operation is
refused, the founder reviews those rights. Never use a DNS token instead.

## 1. Change the policy

Edit the file on a branch, then run `make check`.

The Free plan sets the limits: one rate rule per zone, counted over ten seconds, with
a ten-second block. People behind one shared address share the allowance, so a low
threshold can block a whole office.

## 2. Preview it

On a machine that holds the deploy's identity:

```bash
cd src/ansible
ansible-playbook playbooks/platform.yml --tags controller_edge --check --diff
```

Read every deletion. The deploy replaces the whole rule set and removes any account
exemption that is not in the file. Stop on a permission error.

## 3. Ship it

Merge, then follow the deploy ([Release](release.md)).

## Prove it

1. Run the preview again. It must report no change.
2. Ask a public address for a private name. It must answer 403.

   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' https://jterrazz.com/ \
     -H 'Host: grafana.internal.jterrazz.com'
   ```

3. To test the rate limit, send a short burst of empty `POST` requests to an unused
   path, from an address no client shares. Stop at the first 429, wait ten seconds,
   and check that each public site answers 200.

## If it goes wrong

| Symptom | Gesture |
| --- | --- |
| Real visitors are blocked | revert the change in git and deploy the revert. An edit in the console lasts only until the next deploy |
| A rule from the console disappeared | it was not in the file. Add it there |

## Before any private host goes through the edge

None does today, and Cloudflare Access denies by default. If that changes, the
founder first configures an identity provider and requires a second factor on both
private wildcards. An anonymous request and a login without the second factor must
both fail.
