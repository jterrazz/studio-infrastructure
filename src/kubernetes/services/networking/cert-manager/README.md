# cert-manager

Issues the wildcard certificates of the two private zones, `*.internal.jterrazz.com`
and `*.staging.jterrazz.com`, from Let's Encrypt over DNS-01, and renews them. It is for
whoever wonders why a tailnet-only host shows a publicly trusted certificate. It serves
nothing itself.

## Why it is here

A private host is reachable from the tailnet alone, so Let's Encrypt cannot reach it for
an HTTP challenge. The proof goes through Cloudflare's DNS instead
([ADR-001](../../../../../docs/decisions/001-certificates-are-issued-over-dns-01.md)).
One wildcard per zone means a new private host needs no certificate of its own, and its
name never appears in a public certificate transparency log
([ADR-012](../../../../../docs/decisions/012-private-hostnames-are-wildcard-zones.md)).

## How it works

```mermaid
sequenceDiagram
  participant M as Traefik manifest
  participant CM as cert-manager
  participant CF as Cloudflare DNS
  participant LE as Let's Encrypt
  participant T as Traefik TLSStore

  M->>CM: Certificate for a wildcard zone
  CM->>LE: order
  LE-->>CM: DNS-01 challenge

  CM->>CF: TXT _acme-challenge
  LE->>CF: reads the TXT
  LE-->>CM: certificate
  CM->>T: Secret, served to every private route
```

A `*.zone` host in a manifest is what asks for a wildcard; today only Traefik's own
entries `internal` and `staging` do. Renewal starts 30 days before expiry.

## Boundaries

- It issues nothing an application asks: an application's deploy role grants nothing on
  `cert-manager.io`.
- Public hosts are not its business: the Cloudflare edge terminates their TLS.
- Expiry is the rule `host-certificate-expiring` of [host](../../../host/README.md), which
  names the certificate. Its own checks say whether certificates and the issuer are
  ready. A fact is a check or a rule, never both.

## What was rejected

- **HTTP-01**: nothing answers it on a host the internet cannot reach.
- **One certificate per private host**: each new host would wait on an issuance and
  publish its name.
- **Syncing its token through the Infisical operator**: cert-manager is installed before
  that operator, in the `operators` pass, so the deploy writes the Secret itself.

## What can go wrong

- **After k3s churn the webhook and cainjector lose the API.** Restart all three
  Deployments ([Operate](../../../../../docs/guides/operate.md)).
- **Below 128Mi, reconcile spikes OOM-kill the webhook** and time out `helm --wait`; the
  limits in `upstream/values.yaml` are a floor.
- **A revoked or narrowed DNS-01 token** stops renewals silently for weeks, which is why
  the expiry rule fires at 14 days, two weeks into a failed renewal.
- **The API server calls the webhook from the node's address**, which only an `ipBlock`
  matches: its `webhook` entry is `to: [apiserver]`.

## Not in code

- The DNS-01 token (`CLOUDFLARE_DNS01_TOKEN`, Zone DNS Edit on `jterrazz.com`) is read by
  the deploy from `/host` and written as the Secret `cloudflare-api-token` by the
  `bootstrap` role. Rotating it is
  [Rotate a credential](../../../../../docs/guides/rotate-a-credential.md).
- `upstream/issuers.yaml` (the ClusterIssuer `letsencrypt-production`) is applied by the
  `releases` role once the webhook answers, not by Helm.
- The ACME account is registered to `admin@jterrazz.com`.

## Alerts

A certificate that is not ready is not an outage until the old one expires, so nothing
here is critical. Expiry itself is `host-certificate-expiring`.

### certificates-ready

Why: a Certificate stuck not ready is the first visible sign that the next renewal will fail, weeks before any client sees an expired chain. A warning: an internal dependency drifting, with time to act.

Respond: `kubectl get certificate -A`, describe the one not ready, then follow its
CertificateRequest, Order and Challenge. Recovered when it is Ready with a new expiry.

### issuer-ready

Why: explains a certificate that is not ready: the ACME account or its registration is refused. A detail shown in Studio OS, it notifies nobody.

Respond: `kubectl describe clusterissuer letsencrypt-production` and read the ACME
condition.

### webhook-up

Why: explains failed applies of Certificates and Issuers: the API server cannot reach the admission webhook. A detail; the scrape rule of host names the same pod.

Respond: check the webhook pod and its memory, then restart the three Deployments if the
node was just rebuilt.
