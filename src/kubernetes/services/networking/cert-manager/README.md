# cert-manager

Obtains and renews the certificates of the two private zones,
`*.internal.jterrazz.com` and `*.staging.jterrazz.com`. Thanks to it, a site that
only the tailnet can reach still opens with no browser warning.

It is an operator ([upstream](https://cert-manager.io)): it watches objects in
the cluster and serves no page.

## Why it is here

Let's Encrypt must check that we own a name before it signs a certificate. It
cannot open a private site, so the proof goes through Cloudflare's DNS instead.
This is the DNS-01 challenge
([ADR-001](../../../../../docs/decisions/001-certificates-are-issued-over-dns-01.md)).

One wildcard covers a whole zone. A new private site therefore needs no
certificate of its own, and its name never appears in the public log of issued
certificates
([ADR-012](../../../../../docs/decisions/012-private-hostnames-are-wildcard-zones.md)).

## How it works

```mermaid
sequenceDiagram
  participant M as Traefik manifest
  participant CM as cert-manager
  participant CF as Cloudflare DNS
  participant LE as Let's Encrypt
  participant T as Traefik

  M->>CM: Certificate for a wildcard zone
  CM->>LE: order
  LE-->>CM: DNS-01 challenge

  CM->>CF: TXT _acme-challenge
  LE->>CF: reads the TXT
  LE-->>CM: certificate
  CM->>T: Secret, served on every private route
```

A manifest asks for a wildcard by declaring a host `*.<zone>`. Only
[Traefik](../traefik/README.md) does, in its entries `internal` and `staging`.
Renewal starts 30 days before expiry.

## Boundaries

- **It issues nothing for an application.** The role an application deploys with
  has no right on `cert-manager.io`.
- **Public sites are not its business.** Cloudflare terminates their TLS.
- **Its checks say whether it can issue.** Expiry is a rule of
  [host](../../../host/README.md), `host-certificate-expiring`, which names the
  certificate.

## What was rejected

- **The HTTP-01 challenge.** Let's Encrypt cannot open a site the internet cannot
  reach.
- **One certificate per private site.** Each new site would wait for its
  certificate, and publish its name.
- **Its token through the Infisical operator.** cert-manager is installed before
  that operator, so the deploy writes the Secret itself.

## What can go wrong

- **After k3s restarts, two of its pods can lose the API.** These are the webhook
  and the cainjector. Restart all three Deployments
  ([Operate](../../../../../docs/guides/operate.md)).
- **A lower memory limit breaks it.** Below 128Mi, spikes kill the webhook and
  the release times out. The limits in `upstream/values.yaml` are a floor.
- **A revoked or narrowed DNS token stops renewals in silence.** The expiry rule
  fires at 14 days, two weeks after the first failed renewal.
- **The API server calls the webhook from the node's address.** Only an address
  range matches it in a NetworkPolicy, so that entry says `to: [apiserver]`.

## Not in code

- **The DNS token** is `CLOUDFLARE_DNS01_TOKEN`, the account token
  `studio-certificates`. The deploy reads it from
  `/services/networking/cert-manager`. The `platform_bootstrap` role writes it as
  the Secret `cloudflare-api-token`. To change it:
  [Rotate a credential](../../../../../docs/guides/rotate-a-credential.md).
- **The issuer**, `letsencrypt-production`, is in `upstream/issuers.yaml`. The
  `platform_releases` role applies it once the webhook answers. Helm does not.

## Alerts

Nothing here is critical: the old certificate keeps working until it expires.

### certificates-ready

Why: a certificate is not ready, so its next renewal will fail. Nobody sees it yet, but every private site of that zone would show a browser error once the old one expires.

Respond: run `kubectl get certificate -A` and describe the one that is not ready.
Then follow its CertificateRequest, its Order and its Challenge. Recovered when
it is Ready with a new expiry.

### issuer-ready

Why: Let's Encrypt refuses our account or its registration, so no certificate can be issued or renewed. It explains a certificate that is not ready.

Respond: run `kubectl describe clusterissuer letsencrypt-production` and read the
ACME condition. Recovered when the issuer is Ready.

### webhook-up

Why: the API server cannot have certificates and issuers validated, so a deploy that changes one fails. It explains the failed apply.

Respond: check the webhook pod and its memory. If the node was just rebuilt,
restart the three Deployments. Recovered when the pod answers its scrape again.
