# Edge security

A reviewer of a public route needs to know which requests can reach the
[tunnel](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md).
The [edge policy](../../src/kubernetes/policy/cloudflare.yaml) names the
zones, the filters and the limits. [Security](security.md) describes the
gates a request still has to pass inside the cluster.

## One owner per phase

On every platform deploy the controller reads the zone entry points from
the [Rulesets API](https://developers.cloudflare.com/ruleset-engine/rulesets-api/update/).
It compares rules in order, ignoring generated identifiers, versions and
timestamps. A change replaces the entire phase. The next deploy removes
console edits in either phase. The API supplies the current state, so there
is no second inventory or state file to recover.

- The custom firewall blocks requests for private names sent to a public
  address. A private route still listens only on the tailnet entry point.
- The rate limit bounds bursts from one address at one Cloudflare location.
  Free allows a path filter and counts reads, including assets, alongside
  writes. Clients behind a shared address can exhaust the same allowance.
- Cloudflare applies its default Free protection. Selecting additional
  [managed rules](https://developers.cloudflare.com/waf/managed-rules/) requires
  a plan that supports them. The controller leaves that phase alone.

## Exemptions and identity

An [IP allow rule](https://developers.cloudflare.com/waf/tools/ip-access-rules/)
can bypass both filters across the account. After reconciling all zones the
controller removes account IP exemptions absent from policy. It preserves
blocks, challenges, zone rules and other target types. A failed request
stops the run. The next run reads each phase again before resuming.

The founder owns Access and the identity provider. A private hostname
stays unpublished. A direct tailnet request never passes through Access.
[Check the edge](../guides/check-the-edge.md) explains how to distinguish
a live filter from a private route that simply cannot be reached.
