import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    outcomeOf,
    PRODUCTION,
    PULL_OF_THE_PUSH_PASSWORD,
    PULL_THROUGH_THE_CHART,
    removeFixtures,
    SECRET_DENIAL,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import { A, infisicalSecret, NS_A, NS_B, OWN, PULL } from './__setup__/objects.ts';

const CASES: Case[] = [
    [
        'syncs its own secrets folder into its namespace',
        create(infisicalSecret('own', OWN, { secretType: 'Opaque' })),
        'admitted',
    ],
    [
        'syncs the registry pull pair through the chart template',
        create(infisicalSecret('pull', PULL, PULL_THROUGH_THE_CHART)),
        'admitted',
    ],
    [
        'syncs its own folder from another environment',
        create(infisicalSecret('own', { ...OWN, env: 'prod' }, { secretType: 'Opaque' })),
        SECRET_DENIAL,
    ],
    [
        "syncs a production app's folder from prod into its namespace",
        create(
            infisicalSecret(
                'own',
                { ...OWN, env: 'prod', path: `/applications/${A}` },
                { secretType: 'Opaque' },
                { inNamespace: PRODUCTION },
            ),
        ),
        'admitted',
    ],
    [
        "syncs a service's folder",
        create(infisicalSecret('own', { ...OWN, path: '/services/telemetry/grafana' }, {})),
        SECRET_DENIAL,
    ],
    [
        "syncs the host's folder",
        create(infisicalSecret('own', { ...OWN, path: '/host' }, {})),
        SECRET_DENIAL,
    ],
    [
        'syncs the folder its name had before /applications',
        create(infisicalSecret('own', { ...OWN, path: `/${A}` }, {})),
        SECRET_DENIAL,
    ],
    [
        'templates the registry push password out of the pull folder',
        create(infisicalSecret('pull', PULL, PULL_OF_THE_PUSH_PASSWORD)),
        SECRET_DENIAL,
    ],
    [
        'syncs its folder into another namespace',
        create(infisicalSecret('own', OWN, { secretNamespace: NS_B })),
        SECRET_DENIAL,
    ],
    [
        'hands the platform credentials to a foreign host',
        create(infisicalSecret('own', OWN, {}, { hostAPI: 'https://evil.example' })),
        SECRET_DENIAL,
    ],
    [
        // hazard: the audit's F19: the operator writes the ConfigMap, wherever the CR says.
        "has the operator overwrite a ConfigMap of the cluster's DNS",
        create(
            infisicalSecret(
                'own',
                OWN,
                { secretType: 'Opaque' },
                {
                    spec: {
                        managedKubeConfigMapReferences: [
                            { configMapName: 'coredns', configMapNamespace: 'kube-system' },
                        ],
                    },
                },
            ),
        ),
        SECRET_DENIAL,
    ],
    [
        'has the operator overwrite a ConfigMap, and syncs no Secret at all',
        {
            args: ['create', '-f', '-'],
            manifest: {
                apiVersion: 'secrets.infisical.com/v1alpha1',
                kind: 'InfisicalSecret',
                metadata: { name: 'own', namespace: NS_A },
                spec: {
                    authentication: {
                        universalAuth: {
                            credentialsRef: {
                                secretName: 'infisical-credentials',
                                secretNamespace: 'secrets-infisical',
                            },
                            secretsScope: {
                                envSlug: OWN.env,
                                projectSlug: OWN.project,
                                secretsPath: OWN.path,
                            },
                        },
                    },
                    hostAPI: 'https://eu.infisical.com',
                    managedKubeConfigMapReferences: [
                        { configMapName: 'config', configMapNamespace: 'ai-agentgateway' },
                    ],
                },
            },
        },
        SECRET_DENIAL,
    ],
    [
        'reads every folder below its own, which are other units',
        create(
            infisicalSecret(
                'own',
                { ...OWN, path: '/' },
                { secretType: 'Opaque' },
                {
                    spec: {
                        authentication: {
                            universalAuth: {
                                credentialsRef: {
                                    secretName: 'infisical-credentials',
                                    secretNamespace: 'secrets-infisical',
                                },
                                secretsScope: {
                                    envSlug: OWN.env,
                                    projectSlug: OWN.project,
                                    recursive: true,
                                    secretsPath: OWN.path,
                                },
                            },
                        },
                    },
                },
            ),
        ),
        SECRET_DENIAL,
    ],
    [
        'reads with a token of its own, past the platform credentials',
        create(
            infisicalSecret(
                'own',
                OWN,
                { secretType: 'Opaque' },
                {
                    spec: {
                        tokenSecretReference: {
                            secretName: 'token',
                            secretNamespace: NS_A,
                        },
                    },
                },
            ),
        ),
        SECRET_DENIAL,
    ],
    [
        'writes its synced Secret through a template key the charts never write',
        create(
            infisicalSecret('own', OWN, {
                secretType: 'Opaque',
                template: {
                    data: { KEY: '{{ .KEY.Value }}' },
                    includeAllSecrets: true,
                },
            }),
        ),
        SECRET_DENIAL,
    ],
    [
        'syncs its own folder with the resync interval the charts write',
        create(
            infisicalSecret(
                'own',
                OWN,
                { secretType: 'Opaque' },
                { spec: { syncConfig: { resyncInterval: '60s' } } },
            ),
        ),
        'admitted',
    ],
];

afterAll(removeFixtures);

describe('secrets', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the fixture namespaces and b's volume, then a request under a repository's GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
