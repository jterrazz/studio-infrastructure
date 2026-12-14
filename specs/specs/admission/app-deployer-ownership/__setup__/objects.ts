import { readFileSync } from 'node:fs';
import { parse } from 'yaml';

import { REPOSITORY_ROOT } from '../../../__setup__/kubectl.ts';

// invariant: two repositories that exist nowhere but here, `a` acting and `b` the neighbour it must not touch;
// every request of `a` is a server-side dry run, so admission judges it and nothing is written.
export const A = 'contract-probe-a';
export const B = 'contract-probe-b';
export const KEY = 'studio.jterrazz.com/repository';
// invariant: the fixtures are app namespaces like any other (ADR-023): `<app>-test`, tier app, and
// `<app>` for a shared one; each app is named after its repository (ADR-029).
export const NS_A = `${A}-test`;
export const NS_B = `${B}-test`;
export const appLabels = (app: string, environment: string): Record<string, string> => ({
    'studio.jterrazz.com/app': app,
    'studio.jterrazz.com/environment': environment,
    'studio.jterrazz.com/tier': 'app',
});
export const SHARED_LABELS = {
    'studio.jterrazz.com/app': A,
    'studio.jterrazz.com/scope': 'shared',
    'studio.jterrazz.com/tier': 'app',
};
export const identity = (repository: string): string[] => [
    `--as=github:jterrazz/${repository}`,
    '--as-group=github-actions:jterrazz',
    '--as-group=system:authenticated',
];
// invariant: the one repository the policy pairs with an app named apart from it.
export const PAIRED = { app: 'studio-console', repository: 'studio-os' };

export const namespace = (name: string, labels: Record<string, string>): object => ({
    apiVersion: 'v1',
    kind: 'Namespace',
    metadata: { labels, name },
});

// invariant: `claimedIn` is the namespace of the claim the volume names, as the manifest chart writes it.
export const volume = (
    name: string,
    path: string,
    owner: string,
    { claimedIn, unit }: { claimedIn?: string; unit?: string } = {},
): object => ({
    apiVersion: 'v1',
    kind: 'PersistentVolume',
    metadata: {
        labels: {
            [KEY]: owner,
            ...(unit === undefined ? {} : { 'studio.jterrazz.com/unit': unit }),
        },
        name,
    },
    spec: {
        accessModes: ['ReadWriteOnce'],
        capacity: { storage: '1Mi' },
        ...(claimedIn === undefined ? {} : { claimRef: { name: 'data', namespace: claimedIn } }),
        hostPath: { path },
        persistentVolumeReclaimPolicy: 'Retain',
    },
});

// invariant: a record as the manifest chart renders it: a ConfigMap labelled with its kind and its unit.
export const record = (unit: string): object => ({
    apiVersion: 'v1',
    data: { 'unit.yaml': `name: ${unit}\n` },
    kind: 'ConfigMap',
    metadata: {
        labels: { 'studio.jterrazz.com/record': 'catalog', 'studio.jterrazz.com/unit': unit },
        name: 'contract-probe-catalog',
        namespace: NS_A,
    },
});

export type Reference = { kind?: string; name: string; namespace?: string; port?: number };
export const route = (
    service: Reference,
    middleware?: Reference,
    entryPoints = ['websecure'],
): object => ({
    apiVersion: 'traefik.io/v1alpha1',
    kind: 'IngressRoute',
    metadata: { name: 'contract-probe', namespace: NS_A },
    spec: {
        entryPoints,
        routes: [
            {
                kind: 'Rule',
                match: 'Host(`contract-probe.internal.jterrazz.com`)',
                ...(middleware === undefined ? {} : { middlewares: [middleware] }),
                services: [service],
            },
        ],
    },
});

export const middleware = (spec: object): object => ({
    apiVersion: 'traefik.io/v1alpha1',
    kind: 'Middleware',
    metadata: { name: 'contract-probe', namespace: NS_A },
    spec,
});

export const service = (spec: object): object => ({
    apiVersion: 'v1',
    kind: 'Service',
    metadata: { name: 'contract-probe', namespace: NS_A },
    spec: { ports: [{ port: 3000 }], selector: { 'app.kubernetes.io/name': A }, ...spec },
});

export const binding = (inNamespace: string, role: string, user: string): object => ({
    apiVersion: 'rbac.authorization.k8s.io/v1',
    kind: 'RoleBinding',
    metadata: { name: 'contract-probe', namespace: inNamespace },
    roleRef: { apiGroup: 'rbac.authorization.k8s.io', kind: 'ClusterRole', name: role },
    subjects: [{ apiGroup: 'rbac.authorization.k8s.io', kind: 'User', name: user }],
});

// invariant: the registry template the manifest chart renders, read off the chart test that pins it,
// so the policy's copy of it is checked against the chart's.
export type Suite = { tests: { asserts?: { equal?: { path: string; value: unknown } }[] }[] };

export function isSuite(value: unknown): value is Suite {
    return (
        typeof value === 'object' &&
        value !== null &&
        'tests' in value &&
        Array.isArray(value.tests)
    );
}

export function chartRegistryTemplate(): string {
    const parsed: unknown = parse(
        readFileSync(
            `${REPOSITORY_ROOT}src/kubernetes/charts/manifest/tests/registry_pull_secret_test.yaml`,
            'utf8',
        ),
    );
    if (!isSuite(parsed)) {
        throw new TypeError('registry_pull_secret_test.yaml is no helm-unittest suite');
    }
    const pin = parsed.tests
        .flatMap(({ asserts = [] }) => asserts)
        .find(({ equal }) => equal?.path.endsWith('[".dockerconfigjson"]') ?? false)?.equal?.value;
    if (typeof pin !== 'string') {
        throw new TypeError('registry_pull_secret_test.yaml pins no .dockerconfigjson template');
    }

    return pin;
}

export type Scope = { env: string; path: string; project: string };
export const infisicalSecret = (
    name: string,
    { env, path, project }: Scope,
    reference: Record<string, unknown>,
    { hostAPI = 'https://eu.infisical.com', inNamespace = NS_A } = {},
): object => ({
    apiVersion: 'secrets.infisical.com/v1alpha1',
    kind: 'InfisicalSecret',
    metadata: { name, namespace: inNamespace },
    spec: {
        authentication: {
            universalAuth: {
                credentialsRef: {
                    secretName: 'infisical-credentials',
                    secretNamespace: 'platform-secrets',
                },
                secretsScope: { envSlug: env, projectSlug: project, secretsPath: path },
            },
        },
        hostAPI,
        managedKubeSecretReferences: [
            {
                creationPolicy: 'Orphan',
                secretName: name,
                secretNamespace: inNamespace,
                ...reference,
            },
        ],
    },
});
export const OWN = { env: 'test', path: `/applications/${A}`, project: 'studio-infrastructure' };
// invariant: `prod` is the pull project's env slug, whatever the namespace's environment.
export const PULL = { env: 'prod', path: '/', project: 'studio-ci' };
export const pullReference = (template: string): Record<string, unknown> => ({
    secretType: 'kubernetes.io/dockerconfigjson',
    template: { data: { '.dockerconfigjson': template } },
});
