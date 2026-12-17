import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    ENTRYPOINT_DENIAL,
    HOST_DENIAL,
    MIDDLEWARE_DENIAL,
    outcomeOf,
    PRODUCTION,
    removeFixtures,
    ROUTE_DENIAL,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import { A, certificate, HOST, middleware, NS_A, route } from './__setup__/objects.ts';

const CASES: Case[] = [
    [
        'uses a staging host from the production namespace',
        create(route({ name: A, port: 3000 }, { inNamespace: PRODUCTION })),
        'denied: an app route needs a grant for this namespace and entrypoint',
    ],
    ['routes a host to its own Service', create(route({ name: A, port: 3000 })), 'admitted'],
    [
        "routes a host to another namespace's Service",
        create(route({ name: 'grafana', namespace: 'services-telemetry', port: 3000 })),
        ROUTE_DENIAL,
    ],
    [
        "routes a host through another namespace's Middleware",
        create(
            route(
                { name: A, port: 3000 },
                { middleware: { name: 'security-headers', namespace: 'kube-system' } },
            ),
        ),
        ROUTE_DENIAL,
    ],
    [
        "routes a host through another namespace's Middleware, named by its provider",
        create(
            route(
                { name: A, port: 3000 },
                {
                    middleware: { name: 'services-networking-rate-limit@kubernetescrd' },
                },
            ),
        ),
        ROUTE_DENIAL,
    ],
    [
        "routes a host to Traefik's own API",
        create(route({ kind: 'TraefikService', name: 'api@internal' })),
        ROUTE_DENIAL,
    ],
    [
        'refuses a private host on the tunnel entrypoint',
        create(route({ name: A, port: 3000 }, { entryPoints: ['tunnel'] })),
        'denied: an app route needs a grant for this namespace and entrypoint',
    ],
    [
        "routes a host on an entrypoint of the platform's own",
        create(route({ name: A, port: 3000 }, { entryPoints: ['metrics'] })),
        ENTRYPOINT_DENIAL,
    ],
    [
        "routes a host to Traefik's own API, named as a Service",
        create(route({ name: 'api@internal' })),
        ROUTE_DENIAL,
    ],
    [
        // hazard: a key the rule has never heard of is one it cannot judge.
        'routes a host to its Service through a transport it names',
        create(route({ name: A, port: 3000, serversTransport: 'insecure@file' })),
        ROUTE_DENIAL,
    ],
    [
        "routes a host ahead of the platform's own rules, by priority",
        create(route({ name: A, port: 3000 }, { rule: { priority: 1000 } })),
        ROUTE_DENIAL,
    ],
    [
        'routes a path of its host',
        create(
            route({ name: A, port: 3000 }, { match: `Host(\`${HOST}\`) && PathPrefix(\`/api\`)` }),
        ),
        'admitted',
    ],
    [
        'routes its host, a path left out',
        create(
            route({ name: A, port: 3000 }, { match: `Host(\`${HOST}\`) && !PathPrefix(\`/mcp\`)` }),
        ),
        'admitted',
    ],
    [
        "routes a platform service's host to itself",
        create(route({ name: A, port: 3000 }, { match: 'Host(`grafana.internal.jterrazz.com`)' })),
        HOST_DENIAL,
    ],
    [
        "routes another application's host to itself",
        create(route({ name: A, port: 3000 }, { match: 'Host(`spwn.sh`)' })),
        HOST_DENIAL,
    ],
    [
        'routes every host of the entrypoint to itself',
        create(route({ name: A, port: 3000 }, { match: 'PathPrefix(`/`)' })),
        HOST_DENIAL,
    ],
    [
        "routes its host or a platform service's, in one rule",
        create(
            route(
                { name: A, port: 3000 },
                {
                    match: `Host(\`${HOST}\`) || Host(\`grafana.internal.jterrazz.com\`)`,
                },
            ),
        ),
        HOST_DENIAL,
    ],
    [
        'routes every host that looks like its own, by a pattern',
        create(route({ name: A, port: 3000 }, { match: 'HostRegexp(`.+`)' })),
        HOST_DENIAL,
    ],
    [
        'serves its route with TLS options of its own',
        create(route({ name: A, port: 3000 }, { spec: { tls: { options: { name: 'weak' } } } })),
        ENTRYPOINT_DENIAL,
    ],
    [
        "serves its route with a certificate it resolves for a platform service's name",
        create(
            route(
                { name: A, port: 3000 },
                {
                    spec: {
                        tls: { domains: [{ main: 'grafana.internal.jterrazz.com' }] },
                    },
                },
            ),
        ),
        ENTRYPOINT_DENIAL,
    ],
    [
        // hazard: cert-manager would issue it, for any name of the zone, with the platform's token.
        "asks for a certificate of a platform service's name",
        create(certificate('grafana.internal.jterrazz.com')),
        `refused: User "github:jterrazz/${A}" cannot create resource "certificates" in API group "cert-manager.io" in the namespace "${NS_A}"`,
    ],
    [
        'strips a prefix in a Middleware of its own',
        create(middleware({ stripPrefix: { prefixes: ['/api'] } })),
        'admitted',
    ],
    [
        'forwards the authentication of its route to an address it names',
        create(
            middleware({
                forwardAuth: { address: 'http://grafana.services-telemetry:3000' },
            }),
        ),
        MIDDLEWARE_DENIAL,
    ],
    [
        "forwards its route's requests to an address it names, in a chain",
        create(
            middleware({
                chain: { middlewares: [{ name: 'security-headers@file' }] },
            }),
        ),
        MIDDLEWARE_DENIAL,
    ],
];

afterAll(removeFixtures);

describe('routes', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the fixture namespaces and b's volume, then a request under a repository's GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
