import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    outcomeOf,
    removeFixtures,
    SECRET_DENIAL,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import { A, chartRegistryTemplate, infisicalSecret, OWN, route } from './__setup__/objects.ts';
import { SPWN, spwnObjects } from './__setup__/spwn-web.ts';

const SPWN_OBJECTS = spwnObjects(chartRegistryTemplate());

const CASES: Case[] = [
    // outside: spwn-web, on the published `app` chart: every object that chart writes for it is
    // admitted as it is, and it stays an application like any other for everything else.
    ...Object.entries(SPWN_OBJECTS).map(([what, manifest]): Case => [
        `is spwn-web, on the app chart, and writes ${what}`,
        { ...create(manifest), as: SPWN.app },
        'admitted',
    ]),
    [
        'is spwn-web and routes a host that is not its own',
        {
            ...create(
                route(
                    { name: SPWN.app, port: 80 },
                    { inNamespace: SPWN.namespace, match: 'Host(`sig.news`)' },
                ),
            ),
            as: SPWN.app,
        },
        `denied: an app route is Host(\`<host>\`) with at most a PathPrefix, for a host the platform grants ${SPWN.app} (charts/cluster, applicationHosts)`,
    ],
    [
        "is spwn-web and reads another application's folder",
        {
            ...create(
                infisicalSecret(
                    'own',
                    { env: 'prod', path: '/signews-api', project: 'studio-infrastructure' },
                    { secretType: 'Opaque' },
                    { inNamespace: SPWN.namespace },
                ),
            ),
            as: SPWN.app,
        },
        `denied: an app InfisicalSecret reads /applications/${SPWN.app} in env prod, or the registry pull pair, into its own namespace`,
    ],
    [
        // hazard: temporary, and the clause is spwn-web's alone: no other application reads /<app>.
        "reads the folder its name had on the app chart, which is spwn-web's allowance alone",
        create(infisicalSecret('own', { ...OWN, path: `/${A}` }, { secretType: 'Opaque' })),
        SECRET_DENIAL,
    ],
];

afterAll(removeFixtures);

describe('spwn-web', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the fixture namespaces and b's volume, then a request under a repository's GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
