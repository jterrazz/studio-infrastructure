import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    outcomeOf,
    RECORD_INVALID,
    removeFixtures,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import { A, appLabels, binding, KEY, namespace, NS_A, NS_B, record } from './__setup__/objects.ts';

const CASES: Case[] = [
    [
        'cannot create even a correctly labelled namespace',
        create(namespace(`${A}-prod`, { ...appLabels(A, 'prod'), [KEY]: A })),
        `refused: User "github:jterrazz/${A}" cannot create resource "namespaces" in API group "" at the cluster scope`,
    ],
    ['publishes the Record of its own unit', create(record(A)), 'admitted'],
    [
        'publishes a Record that speaks for a platform service',
        create(record('grafana')),
        `denied: a Record in ${NS_A} is the Application ${A}, environment staging`,
    ],
    [
        'publishes a Record that claims another namespace',
        create(record(A, { namespace: NS_B })),
        `denied: a Record in ${NS_A} states namespace ${NS_A}, not ${NS_B}`,
    ],
    [
        'publishes a Record of another environment, to green-wash prod from staging',
        create(record(A, { environment: 'prod' })),
        `denied: a Record in ${NS_A} is the Application ${A}, environment staging`,
    ],
    [
        "points a check at another namespace's Service, to borrow its verdict",
        create(
            record(A, {
                checks: [
                    {
                        expect: '200',
                        for: '5m',
                        internal: `http://web.${NS_B}.svc.cluster.local:3000/health`,
                        level: 'service',
                        name: 'web',
                        severity: 'critical',
                        type: 'http',
                    },
                ],
            }),
        ),
        `denied: a check of a Record in ${NS_A} dials a Service of ${NS_A} alone`,
    ],
    [
        'publishes a check that writes',
        create(
            record(A, {
                checks: [
                    {
                        expect: '200',
                        for: '5m',
                        internal: `http://web.${NS_A}.svc.cluster.local:3000/track`,
                        level: 'service',
                        method: 'POST',
                        name: 'web',
                        severity: 'critical',
                        type: 'http',
                    },
                ],
            }),
        ),
        RECORD_INVALID,
    ],
    ...[NS_A, NS_B, 'telemetry-victoria-metrics'].map((target): Case => [
        `cannot grant access in ${target}`,
        create(binding(target, 'app-namespace-admin', `github:jterrazz/${A}`)),
        `refused: User "github:jterrazz/${A}" cannot create resource "rolebindings" in API group "rbac.authorization.k8s.io" in the namespace "${target}"`,
    ]),
    [
        'cannot weaken Pod Security in its own namespace',
        {
            args: [
                'label',
                'namespace',
                NS_A,
                'pod-security.kubernetes.io/enforce=privileged',
                '--overwrite',
            ],
        },
        `refused: User "github:jterrazz/${A}" cannot patch resource "namespaces" in API group "" in the namespace "${NS_A}"`,
    ],
];

afterAll(removeFixtures);

describe('policy', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the fixture namespaces and b's volume, then a request under a repository's GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
