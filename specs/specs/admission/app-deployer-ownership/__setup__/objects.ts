import { readFileSync } from 'node:fs';
import { parse } from 'yaml';

import { REPOSITORY_ROOT } from '../../../__setup__/kubectl.ts';

// invariant: two repositories that exist nowhere but here, `a` acting and `b` the neighbour it must not touch;
// every request of `a` is a server-side dry run, so admission judges it and nothing is written.
export const A = 'contract-probe-a';
export const B = 'contract-probe-b';
export const KEY = 'studio.jterrazz.com/repository';
// invariant: the fixtures are app namespaces like any other (ADR-023): `<app>-staging`, tier application,
// and `<app>-prod` for production; each app is named after its repository (ADR-029). `staging` is an
// environment of the policy's closed list (charts/cluster, environments).
export const NS_A = `${A}-staging`;
export const NS_B = `${B}-staging`;
// invariant: the one host the upgrade test grants `a` (charts/cluster/tests/fixtures/policy/applications.yaml).
export const HOST = 'contract-probe.internal.jterrazz.com';
export const appLabels = (app: string, environment: string): Record<string, string> => ({
    'studio.jterrazz.com/app': app,
    'studio.jterrazz.com/environment': environment,
    'studio.jterrazz.com/tier': 'application',
});
export const OBSOLETE_LABELS = {
    'studio.jterrazz.com/app': A,
    'studio.jterrazz.com/scope': 'shared',
    'studio.jterrazz.com/tier': 'application',
};
export const identity = (repository: string): string[] => [
    `--as=github:jterrazz/${repository}`,
    '--as-group=github-actions:jterrazz',
    '--as-group=system:authenticated',
];
// invariant: a repository the upgrade test pairs with an app named apart from it
// (charts/cluster/tests/fixtures/policy/applications.yaml, repositoryApplications); neither exists anywhere else.
export const PAIRED = {
    app: 'contract-probe-console',
    repository: 'contract-probe-monorepo',
};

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
        hostPath: { path, type: 'Directory' },
        persistentVolumeReclaimPolicy: 'Retain',
    },
});

// invariant: a Record as the manifest chart renders it (charts/cluster, crds/record.yaml): named
// after its unit, in NS_A, an Application of NS_A's environment; `spec` lays a case's one change over it.
export const record = (name: string, spec: Record<string, unknown> = {}): object => ({
    apiVersion: 'studio.jterrazz.com/v1',
    kind: 'Record',
    metadata: { name, namespace: NS_A },
    spec: {
        capability: 'application',
        checks: [],
        consumes: [],
        dashboards: [],
        environment: 'staging',
        exposes: [],
        kind: 'Application',
        namespace: NS_A,
        title: name,
        volumes: [],
        workloads: [],
        ...spec,
    },
});

export type Reference = Record<string, unknown> & { name: string };
// invariant: `rule` and `spec` are laid over what the charts write, so a case states the one key it adds.
export const route = (
    service: Reference,
    {
        entryPoints = ['websecure'],
        inNamespace = NS_A,
        match = `Host(\`${HOST}\`)`,
        middleware,
        rule = {},
        spec = {},
    }: {
        entryPoints?: string[];
        inNamespace?: string;
        match?: string;
        middleware?: Reference;
        rule?: object;
        spec?: object;
    } = {},
): object => ({
    apiVersion: 'traefik.io/v1alpha1',
    kind: 'IngressRoute',
    metadata: { name: 'contract-probe', namespace: inNamespace },
    spec: {
        entryPoints,
        routes: [
            {
                kind: 'Rule',
                match,
                ...(middleware === undefined ? {} : { middlewares: [middleware] }),
                services: [service],
                ...rule,
            },
        ],
        ...spec,
    },
});

// invariant: the six ranges both charts leave out of `internet`: the pods, the node, the Mac behind
// it, the tailnet, OrbStack's network and the link-local addresses.
export const PRIVATE_RANGES = [
    '10.0.0.0/8',
    '172.16.0.0/12',
    '192.168.0.0/16',
    '100.64.0.0/10',
    '198.19.0.0/16',
    '169.254.0.0/16',
];
export const networkPolicy = (egress: object[], inNamespace = NS_A): object => ({
    apiVersion: 'networking.k8s.io/v1',
    kind: 'NetworkPolicy',
    metadata: { name: 'contract-probe', namespace: inNamespace },
    spec: { egress, podSelector: {}, policyTypes: ['Egress'] },
});

export const middleware = (spec: object): object => ({
    apiVersion: 'traefik.io/v1alpha1',
    kind: 'Middleware',
    metadata: { name: 'contract-probe', namespace: NS_A },
    spec,
});

export const service = (spec: object, inNamespace = NS_A): object => ({
    apiVersion: 'v1',
    kind: 'Service',
    metadata: { name: 'contract-probe', namespace: inNamespace },
    spec: {
        ports: [{ port: 3000 }],
        selector: { 'app.kubernetes.io/name': A },
        ...spec,
    },
});

export const certificate = (dnsName: string): object => ({
    apiVersion: 'cert-manager.io/v1',
    kind: 'Certificate',
    metadata: { name: 'contract-probe', namespace: NS_A },
    spec: {
        dnsNames: [dnsName],
        issuerRef: { kind: 'ClusterIssuer', name: 'letsencrypt-production' },
        secretName: 'contract-probe-tls',
    },
});

export const binding = (inNamespace: string, role: string, user: string): object => ({
    apiVersion: 'rbac.authorization.k8s.io/v1',
    kind: 'RoleBinding',
    metadata: { name: 'contract-probe', namespace: inNamespace },
    roleRef: {
        apiGroup: 'rbac.authorization.k8s.io',
        kind: 'ClusterRole',
        name: role,
    },
    subjects: [{ apiGroup: 'rbac.authorization.k8s.io', kind: 'User', name: user }],
});

// invariant: the registry template the manifest chart renders, read off the chart test that pins it,
// so the policy's copy of it is checked against the chart's.
export type Suite = {
    tests: { asserts?: { equal?: { path: string; value: unknown } }[] }[];
};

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
    {
        hostAPI = 'https://eu.infisical.com',
        inNamespace = NS_A,
        spec = {},
    }: { hostAPI?: string; inNamespace?: string; spec?: object } = {},
): object => ({
    apiVersion: 'secrets.infisical.com/v1alpha1',
    kind: 'InfisicalSecret',
    metadata: { name, namespace: inNamespace },
    spec: {
        authentication: {
            universalAuth: {
                credentialsRef: {
                    secretName: 'infisical-credentials',
                    secretNamespace: 'services-secrets',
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
        ...spec,
    },
});
export const OWN = {
    env: 'staging',
    path: `/applications/${A}`,
    project: 'studio-infrastructure',
};
// invariant: `prod` is the pull project's env slug, whatever the namespace's environment.
export const PULL = { env: 'prod', path: '/', project: 'studio-ci' };
export const pullReference = (template: string): Record<string, unknown> => ({
    secretType: 'kubernetes.io/dockerconfigjson',
    template: { data: { '.dockerconfigjson': template } },
});
