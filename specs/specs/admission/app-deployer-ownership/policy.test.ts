import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    NAMING_DENIAL,
    outcomeOf,
    RECORD_INVALID,
    removeFixtures,
    RESERVED_DENIAL,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import {
    A,
    appLabels,
    B,
    binding,
    KEY,
    namespace,
    NS_A,
    NS_B,
    OBSOLETE_LABELS,
    PAIRED,
    record,
} from './__setup__/objects.ts';

const CASES: Case[] = [
    [
        'binds app-namespace-admin to itself in its own namespace',
        create(binding(NS_A, 'app-namespace-admin', `github:jterrazz/${A}`)),
        'admitted',
    ],
    [
        'creates a namespace labelled as itself',
        {
            ...create(namespace(`${B}-prod`, { ...appLabels(B, 'prod'), [KEY]: B })),
            as: B,
        },
        'admitted',
    ],
    [
        'creates a namespace named apart from the app and environment it states',
        create(namespace(`${B}-prod`, { ...appLabels(A, 'prod'), [KEY]: A })),
        NAMING_DENIAL,
    ],
    [
        'creates a shared namespace that also states an environment',
        create(
            namespace(`${A}-prod`, {
                ...OBSOLETE_LABELS,
                'studio.jterrazz.com/environment': 'prod',
                [KEY]: A,
            }),
        ),
        NAMING_DENIAL,
    ],
    [
        "creates a namespace for another repository's app, to read its folder",
        create(namespace(`${B}-prod`, { ...appLabels(B, 'prod'), [KEY]: A })),
        `denied: an app namespace states an app named ${A}, or one the policy pairs with it`,
    ],
    [
        "creates a shared namespace for another repository's app, to read its prod folder",
        create(
            namespace(B, {
                ...OBSOLETE_LABELS,
                'studio.jterrazz.com/app': B,
                [KEY]: A,
            }),
        ),
        `denied: an app namespace states an app named ${A}, or one the policy pairs with it`,
    ],
    [
        'creates a namespace for the app the policy pairs it with',
        {
            ...create(
                namespace(`${PAIRED.app}-staging`, {
                    ...appLabels(PAIRED.app, 'staging'),
                    [KEY]: PAIRED.repository,
                }),
            ),
            as: PAIRED.repository,
        },
        'admitted',
    ],
    [
        // hazard: `<app>-<a>-<b>` would also be the instance of an app named `<app>-<a>`.
        'creates a namespace whose environment holds a hyphen',
        create(namespace(`${A}-web-prod`, { ...appLabels(A, 'web-prod'), [KEY]: A })),
        NAMING_DENIAL,
    ],
    [
        // invariant: the environments are a closed list, so `<app>-<environment>` splits one way.
        'creates a namespace for an environment the platform does not hold',
        create(namespace(`${A}-next`, { ...appLabels(A, 'next'), [KEY]: A })),
        NAMING_DENIAL,
    ],
    [
        // hazard: a repository named `services-x` would otherwise name a namespace every
        // `services-*` rule of the cluster reads as the platform's own.
        "creates a namespace under the platform's prefix",
        {
            ...create(
                namespace('services-probe-prod', {
                    ...appLabels('services-probe', 'prod'),
                    [KEY]: 'services-probe',
                }),
            ),
            as: 'services-probe',
        },
        RESERVED_DENIAL,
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
    [
        "binds itself in another app's namespace",
        create(binding(NS_B, 'app-namespace-admin', `github:jterrazz/${A}`)),
        `denied: namespace ${NS_B} is not owned by ${A}`,
    ],
    [
        'binds cluster-admin in its own namespace',
        create(binding(NS_A, 'cluster-admin', `github:jterrazz/${A}`)),
        `refused: user "github:jterrazz/${A}" (groups=["github-actions:jterrazz" "system:authenticated"]) is attempting to grant RBAC permissions not currently held:`,
    ],
    [
        'binds app-namespace-admin to another subject',
        create(binding(NS_A, 'app-namespace-admin', `github:jterrazz/${B}`)),
        'denied: an app RoleBinding binds app-namespace-admin to its own identity only',
    ],
    [
        'writes into a platform namespace',
        create(binding('services-telemetry', 'app-namespace-admin', `github:jterrazz/${A}`)),
        `denied: namespace services-telemetry is not owned by ${A}`,
    ],
    [
        'creates a namespace labelled as another repository',
        create(namespace(`${A}-prod`, { ...appLabels(A, 'prod'), [KEY]: B })),
        `denied: namespaces ${A}-prod must carry ${KEY}=${A}`,
    ],
    [
        'creates its namespace with a privileged Pod Security label',
        create(
            namespace(`${A}-prod`, {
                ...appLabels(A, 'prod'),
                [KEY]: A,
                'pod-security.kubernetes.io/enforce': 'privileged',
            }),
        ),
        'denied: a namespace created by an app may not opt out of Pod Security',
    ],
    [
        "relabels another app's namespace as its own",
        { args: ['label', 'namespace', NS_B, `${KEY}=${A}`, '--overwrite'] },
        `denied: namespaces ${NS_B} must carry ${KEY}=${A}`,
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
