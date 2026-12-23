# cert-manager

Obtains and renews the certificates of the private sites. Thanks to it, a tool that only
the founder can reach still opens with no browser warning
([upstream](https://cert-manager.io)).

## Why it is here

Let's Encrypt gives free certificates, once you prove you own the name. The usual proof is
to answer a request from the internet, and a private site cannot. So the proof goes through
DNS: cert-manager writes a temporary record, and Let's Encrypt reads it
([ADR-001](../../../../../docs/decisions/001-certificates-are-issued-over-dns-01.md)).

**One certificate covers a whole zone**, `*.internal.jterrazz.com` or
`*.staging.jterrazz.com`. A new private site needs none of its own, and its name never
appears in the public log of issued certificates
([ADR-012](../../../../../docs/decisions/012-private-hostnames-are-wildcard-zones.md)).

## How it works

1. [Traefik](../traefik/README.md)'s manifest declares the two wildcard hosts.
2. cert-manager orders a certificate for each and proves ownership through Cloudflare's DNS.
3. Traefik serves the result on every private route.
4. Thirty days before expiry, it starts again.

## Its limits

- **It does nothing for public sites.** Cloudflare holds their certificates.
- **It does nothing for an application.** An application's deploy has no right to ask.
- **Its checks say whether it can issue.** The approaching expiry is a rule of the
  [host](../../../host/README.md#host-certificate-expiring), which names the certificate.

## What can go wrong

- **After k3s restarts, two of its pods can lose the API**: the webhook and the cainjector.
  Restart all three Deployments ([Operate](../../../../../docs/guides/operate.md)).
- **Less memory breaks it.** Below 128Mi the webhook is killed and the deploy times out.
- **A revoked DNS token stops renewals in silence.** The expiry rule fires 14 days before
  the end, so about two weeks after the first failed renewal.
- **The API server calls the webhook from the machine's own address.** That is why the
  manifest says `to: [apiserver]`.

It is installed before the tool that delivers secrets, so the deploy hands it its DNS token
directly. To change that token:
[Rotate a credential](../../../../../docs/guides/rotate-a-credential.md).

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
