import { readFileSync } from 'node:fs';
import { parse } from 'yaml';

import { REPOSITORY_ROOT } from '../../../__setup__/kubectl.ts';

// invariant: two repositories that exist nowhere but here, `a` acting and `b` the neighbour it must not touch;
// every request of `a` is a server-side dry run, so admission judges it and nothing is written.
export const A = 'contract-probe-a';
export const B = 'contract-probe-b';
export const KEY = 'studio.jterrazz.com/repository';
// invariant: the fixtures are app namespaces like any other (ADR-023): `<app>-staging`, tier app,
// and `<app>` for a shared one; each app is named after its repository (ADR-029). `staging` is an
// environment of the policy's closed list (charts/cluster, environments).
export const NS_A = `${A}-staging`;
export const NS_B = `${B}-staging`;
// invariant: the one host the upgrade test grants `a` (charts/cluster/ci/admission-values.yaml).
export const HOST = 'contract-probe.internal.jterrazz.com';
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
    spec: { ports: [{ port: 3000 }], selector: { 'app.kubernetes.io/name': A }, ...spec },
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
        ...spec,
    },
});
export const OWN = { env: 'staging', path: `/applications/${A}`, project: 'studio-infrastructure' };
// invariant: `prod` is the pull project's env slug, whatever the namespace's environment.
export const PULL = { env: 'prod', path: '/', project: 'studio-ci' };
export const pullReference = (template: string): Record<string, unknown> => ({
    secretType: 'kubernetes.io/dockerconfigjson',
    template: { data: { '.dockerconfigjson': template } },
});

// outside: spwn-web is not this estate's to migrate: it deploys through the published `app` chart,
// and these are the objects that chart writes for it, shaped as the live cluster holds them
// (2026-12). hazard: temporary, the two that differ from the manifest chart's (a /<app> secrets
// folder, a volume that names no claim): charts/cluster, legacyChartApps.
export const SPWN = { app: 'spwn-web', host: 'spwn.sh', namespace: 'spwn-web-prod' };
export const SPWN_LABELS = {
    'app.kubernetes.io/name': SPWN.app,
    'studio.jterrazz.com/environment': 'prod',
};
export const spwnObjects = (registryTemplate: string): Record<string, object> => ({
    'its dashboard': {
        apiVersion: 'v1',
        data: { 'spwn-web.json': '{}' },
        kind: 'ConfigMap',
        metadata: {
            labels: { ...SPWN_LABELS, grafana_dashboard: '1' },
            name: 'spwn-web-dashboard',
            namespace: SPWN.namespace,
        },
    },
    'its network policy': {
        apiVersion: 'networking.k8s.io/v1',
        kind: 'NetworkPolicy',
        metadata: { labels: SPWN_LABELS, name: SPWN.app, namespace: SPWN.namespace },
        spec: {
            egress: [
                {
                    ports: [
                        { port: 53, protocol: 'UDP' },
                        { port: 53, protocol: 'TCP' },
                    ],
                    to: [{ namespaceSelector: {} }],
                },
                { to: [{ ipBlock: { cidr: '0.0.0.0/0', except: PRIVATE_RANGES } }] },
            ],
            ingress: [
                {
                    from: [
                        {
                            namespaceSelector: {
                                matchLabels: { 'kubernetes.io/metadata.name': 'kube-system' },
                            },
                        },
                    ],
                    ports: [{ port: 3000 }],
                },
            ],
            podSelector: { matchLabels: { 'app.kubernetes.io/name': SPWN.app } },
            policyTypes: ['Ingress', 'Egress'],
        },
    },
    'its registry pull pair': {
        ...infisicalSecret(
            'spwn-web-registry-infisical',
            PULL,
            { ...pullReference(registryTemplate), secretName: 'registry-credentials' },
            { inNamespace: SPWN.namespace, spec: { syncConfig: { resyncInterval: '60s' } } },
        ),
    },
    'its route, on the tunnel': {
        ...route(
            { name: SPWN.app, port: 80 },
            {
                entryPoints: ['tunnel'],
                inNamespace: SPWN.namespace,
                match: `Host(\`${SPWN.host}\`)`,
            },
        ),
    },
    'its secrets, from the folder the app chart reads': {
        ...infisicalSecret(
            'spwn-web-infisical',
            { env: 'prod', path: `/${SPWN.app}`, project: 'studio-infrastructure' },
            { secretType: 'Opaque' },
            { inNamespace: SPWN.namespace, spec: { syncConfig: { resyncInterval: '60s' } } },
        ),
    },
    'its Service, on port 80': {
        apiVersion: 'v1',
        kind: 'Service',
        metadata: { labels: SPWN_LABELS, name: SPWN.app, namespace: SPWN.namespace },
        spec: {
            ports: [{ port: 80, targetPort: 3000 }],
            selector: { 'app.kubernetes.io/name': SPWN.app },
            type: 'ClusterIP',
        },
    },
    'a volume that names no claim, as the app chart writes one': volume(
        'spwn-web-prod-data',
        '/var/lib/k8s-data/spwn-web-prod',
        SPWN.app,
    ),
    'its workload': {
        apiVersion: 'apps/v1',
        kind: 'Deployment',
        metadata: { labels: SPWN_LABELS, name: SPWN.app, namespace: SPWN.namespace },
        spec: {
            selector: { matchLabels: { 'app.kubernetes.io/name': SPWN.app } },
            template: {
                metadata: { labels: SPWN_LABELS },
                spec: {
                    containers: [
                        {
                            image: 'registry.internal.jterrazz.com/spwn-web:contract-probe',
                            name: SPWN.app,
                            securityContext: {
                                allowPrivilegeEscalation: false,
                                capabilities: { drop: ['ALL'] },
                                runAsNonRoot: true,
                                seccompProfile: { type: 'RuntimeDefault' },
                            },
                        },
                    ],
                },
            },
        },
    },
});
