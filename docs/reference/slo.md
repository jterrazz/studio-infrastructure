# Public service objectives

Each production journey targets **99.5% of requests without a 5xx response
over the trailing 30 days**. That is five errors per thousand requests. The
Host ingress dashboard shows the successful fraction and the remaining
fraction of this error budget. Negative means exhausted.

| Product | Journey | Traefik route names over a transition |
| --- | --- | --- |
| signews-api | `signews.jterrazz.com` | 0, api, public |
| signews-api | `signews-next.jterrazz.com` | 1, api-next, public-next |
| signews-web | `sig.news` | 0, web |
| jterrazz-web | `www.jterrazz.com` | 0, www |

Sum counter increases by journey before dividing. Keep the two API routes
separate. Exclude staging, redirects on other hosts, internal calls and MCP.
Only infer zero errors from an absent error counter when the total exists.
No requests means unknown. A missing route counter for fifteen minutes with
five minutes of confirmation warns separately. Inspect collection gaps and
check the aliases against the rendered public routes after a rename.

**One burn warning per journey** when 5xx exceed 3% over both six hours and
thirty minutes, with at least twenty errors in six hours. This is six times
the allowed rate. Check the latest release, failing paths and response
codes. Recovery needs the short or long window to clear, or the error
count to fall below twenty. Low traffic can hide a total outage.

Review monthly beside Better Stack's time availability for each URL.
Cloudflare cache hits and downtime before Traefik are invisible to this
request measure. A 4xx counts as a response even when the user cannot
complete a journey. A successful pipeline alone cannot prove publication.
