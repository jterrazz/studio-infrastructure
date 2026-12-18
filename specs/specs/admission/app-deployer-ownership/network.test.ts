import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    outcomeOf,
    POLICY_DENIAL,
    removeFixtures,
    SERVICE_DENIAL,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import { networkPolicy, PRIVATE_RANGES, service } from './__setup__/objects.ts';

const CASES: Case[] = [
    ['fronts its own pods with a ClusterIP Service', create(service({})), 'admitted'],
    [
        'lets its pods reach the public internet, every private range left out',
        create(
            networkPolicy([{ to: [{ ipBlock: { cidr: '0.0.0.0/0', except: PRIVATE_RANGES } }] }]),
        ),
        'admitted',
    ],
    [
        "lets its pods reach a platform capability by its namespace's name",
        create(
            networkPolicy([
                {
                    to: [
                        {
                            namespaceSelector: {
                                matchLabels: {
                                    'kubernetes.io/metadata.name': 'telemetry-victoria-metrics',
                                },
                            },
                        },
                    ],
                },
            ]),
        ),
        'admitted',
    ],
    [
        'lets its pods reach the node, by its address',
        create(networkPolicy([{ to: [{ ipBlock: { cidr: '198.19.249.2/32' } }] }])),
        POLICY_DENIAL,
    ],
    [
        'lets its pods reach every address, the tailnet included',
        create(networkPolicy([{ to: [{ ipBlock: { cidr: '0.0.0.0/0' } }] }])),
        POLICY_DENIAL,
    ],
    [
        // invariant: `a` is granted `records` (charts/cluster/tests/fixtures/policy/applications.yaml); kube-router
        // judges egress after DNAT, so the API server is the node's address and only its port is named.
        "lets a reader of the Records reach the API server's port, at any address",
        create(
            networkPolicy([
                {
                    ports: [{ port: 6443, protocol: 'TCP' }],
                    to: [{ ipBlock: { cidr: '0.0.0.0/0' } }],
                },
            ]),
        ),
        'admitted',
    ],
    [
        'lets a reader of the Records reach every address on another port as well',
        create(
            networkPolicy([
                {
                    ports: [
                        { port: 6443, protocol: 'TCP' },
                        { port: 443, protocol: 'TCP' },
                    ],
                    to: [{ ipBlock: { cidr: '0.0.0.0/0' } }],
                },
            ]),
        ),
        POLICY_DENIAL,
    ],
    [
        'lets its pods reach the internet with one private range left in',
        create(
            networkPolicy([
                {
                    to: [{ ipBlock: { cidr: '0.0.0.0/0', except: PRIVATE_RANGES.slice(1) } }],
                },
            ]),
        ),
        POLICY_DENIAL,
    ],
    [
        'lets its pods reach everything, by a rule that names no peer',
        create(networkPolicy([{ ports: [{ port: 443 }] }])),
        POLICY_DENIAL,
    ],
    [
        "opens a port on the node through k3s' ServiceLB",
        create(service({ type: 'LoadBalancer' })),
        SERVICE_DENIAL,
    ],
    [
        "names another unit's Service as its own, by ExternalName",
        create(
            service({
                externalName: 'kaneo-postgres.workspace-kaneo.svc.cluster.local',
                type: 'ExternalName',
            }),
        ),
        SERVICE_DENIAL,
    ],
];

afterAll(removeFixtures);

describe('network', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the fixture namespaces and b's volume, then a request under a repository's GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
