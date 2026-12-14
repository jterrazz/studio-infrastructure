import { afterAll, describe, expect, test } from 'vitest';

import { kubectl } from '../../__setup__/kubectl.ts';
import {
    A,
    appLabels,
    B,
    binding,
    certificate,
    chartRegistryTemplate,
    HOST,
    identity,
    infisicalSecret,
    KEY,
    middleware,
    namespace,
    networkPolicy,
    NS_A,
    NS_B,
    OWN,
    PAIRED,
    PRIVATE_RANGES,
    PULL,
    pullReference,
    record,
    route,
    service,
    SHARED_LABELS,
    SPWN,
    spwnObjects,
    volume,
} from './__setup__/objects.ts';

// invariant: a shared app's namespace is the app's own name (ADR-023).
const SHARED = A;
const PULL_THROUGH_THE_CHART = pullReference(chartRegistryTemplate());
const PULL_OF_THE_PUSH_PASSWORD = pullReference('{{ .DOCKER_REGISTRY_PASSWORD.Value }}');
const SECRET_DENIAL = `denied: an app InfisicalSecret reads /applications/${A} in env staging, or the registry pull pair, into its own namespace`;
const VOLUME_DENIAL =
    'denied: an app volume is <instance>-<volume>, a hostPath under /var/lib/k8s-data/<instance>, claimed from the namespace of an instance of its own app';
const ROUTE_DENIAL =
    'denied: an app route names Services and Middlewares of its own namespace only';
const ENTRYPOINT_DENIAL =
    "denied: an app route listens on websecure or tunnel, with the platform's TLS options";
const MIDDLEWARE_DENIAL = 'denied: an app Middleware strips a prefix or redirects, nothing else';
const SERVICE_DENIAL = 'denied: an app Service is a ClusterIP with no external address';
const HOST_DENIAL = `denied: an app route is Host(\`<host>\`) with at most a PathPrefix, for a host the platform grants ${A} (charts/cluster, applicationHosts)`;
const POLICY_DENIAL =
    'denied: an app NetworkPolicy dials named peers or the public internet, never a private address range';
const RESERVED_DENIAL = 'denied: an app namespace is never default, kube-* or platform-*';
const NAMING_DENIAL =
    'denied: an app namespace is <app>-<environment>, or <app> when shared, as its studio.jterrazz.com/ labels state';

// invariant: the RoleBinding a's deploy grants itself, under its own name: its namespaced writes
// reach admission only through it.
const DEPLOY_BINDING = {
    ...binding(NS_A, 'app-namespace-admin', `github:jterrazz/${A}`),
    metadata: { name: 'contract-probe-deploy', namespace: NS_A },
};

const SPWN_OBJECTS = spwnObjects(chartRegistryTemplate());

const FIXTURES = [
    namespace(SPWN.namespace, { ...appLabels(SPWN.app, 'prod'), [KEY]: SPWN.app }),
    {
        ...binding(SPWN.namespace, 'app-namespace-admin', `github:jterrazz/${SPWN.app}`),
        metadata: { name: 'contract-probe-deploy', namespace: SPWN.namespace },
    },
    namespace(NS_A, { ...appLabels(A, 'staging'), [KEY]: A }),
    DEPLOY_BINDING,
    namespace(SHARED, { ...SHARED_LABELS, [KEY]: A }),
    { ...DEPLOY_BINDING, metadata: { name: 'contract-probe-deploy', namespace: SHARED } },
    namespace(NS_B, { ...appLabels(B, 'staging'), [KEY]: B }),
    volume(`${B}-data`, `/var/lib/k8s-data/${B}`, B),
];

// invariant: a request is the kubectl arguments after the verb's own, and the manifest it sends, if any.
type Request = { args: string[]; as?: string; manifest?: object };

const create = (manifest: object): Request => ({ args: ['create', '-f', '-'], manifest });

// invariant: admitted, the policy's own sentence when it denies, or the first line of any other refusal (RBAC's).
async function outcomeOf({ args, as = A, manifest }: Request): Promise<string> {
    const outcome = await kubectl(
        [...args, '--dry-run=server', ...identity(as)],
        manifest === undefined ? '' : JSON.stringify(manifest),
    );
    if (outcome.code === 0) {
        return 'admitted';
    }
    const [refusal = ''] = outcome.stderr.trim().split('\n');
    const denied = /denied request: (?<reason>.+)$/u.exec(refusal)?.groups?.reason;

    return denied === undefined
        ? `refused: ${refusal.replace(/^.*?forbidden: /u, '')}`
        : `denied: ${denied}`;
}

// hazard: a namespace deletes asynchronously: the cleanup waits for it, or the next run would meet its
// fixtures terminating. Applying them is idempotent, so every test states them as its Given.
const FIXTURE_LIST = JSON.stringify({ apiVersion: 'v1', items: FIXTURES, kind: 'List' });

async function applyFixtures(): Promise<void> {
    const applied = await kubectl(['apply', '-f', '-'], FIXTURE_LIST);
    if (applied.code !== 0) {
        throw new Error(`the ownership fixtures did not apply, as admin: ${applied.stderr}`);
    }
}

afterAll(async () => {
    await kubectl(['delete', '--ignore-not-found', '-f', '-'], FIXTURE_LIST);
});

const CASES: [string, Request, string][] = [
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
        "syncs a shared app's folder from prod into its namespace",
        create(
            infisicalSecret(
                'own',
                { ...OWN, env: 'prod', path: `/applications/${SHARED}` },
                { secretType: 'Opaque' },
                { inNamespace: SHARED },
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
                                secretNamespace: 'platform-secrets',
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
                        { configMapName: 'config', configMapNamespace: 'platform-ai' },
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
                                    secretNamespace: 'platform-secrets',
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
                { spec: { tokenSecretReference: { secretName: 'token', secretNamespace: NS_A } } },
            ),
        ),
        SECRET_DENIAL,
    ],
    [
        'writes its synced Secret through a template key the charts never write',
        create(
            infisicalSecret('own', OWN, {
                secretType: 'Opaque',
                template: { data: { KEY: '{{ .KEY.Value }}' }, includeAllSecrets: true },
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
    [
        'binds app-namespace-admin to itself in its own namespace',
        create(binding(NS_A, 'app-namespace-admin', `github:jterrazz/${A}`)),
        'admitted',
    ],
    [
        'creates a namespace labelled as itself',
        create(namespace(`${A}-prod`, { ...appLabels(A, 'prod'), [KEY]: A })),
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
                ...SHARED_LABELS,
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
        create(namespace(B, { ...SHARED_LABELS, 'studio.jterrazz.com/app': B, [KEY]: A })),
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
        // hazard: a repository named `platform-x` would otherwise name a namespace every
        // `platform-*` rule of the cluster reads as the platform's own.
        "creates a namespace under the platform's prefix",
        {
            ...create(
                namespace('platform-probe-prod', {
                    ...appLabels('platform-probe', 'prod'),
                    [KEY]: 'platform-probe',
                }),
            ),
            as: 'platform-probe',
        },
        RESERVED_DENIAL,
    ],
    [
        "creates its shared instance's volume, for a claim of that namespace",
        create(volume(`${A}-data`, `/var/lib/k8s-data/${A}`, A, { claimedIn: SHARED })),
        'admitted',
    ],
    [
        "creates a second volume under its instance's directory",
        create(
            volume(`${A}-staging-cache`, `/var/lib/k8s-data/${A}-staging/cache`, A, {
                claimedIn: NS_A,
            }),
        ),
        'admitted',
    ],
    [
        "creates its volume for a claim of its instance's namespace",
        create(
            volume(`${A}-staging-data`, `/var/lib/k8s-data/${A}-staging`, A, { claimedIn: NS_A }),
        ),
        'admitted',
    ],
    [
        // hazard: an unclaimed volume is bound by whichever claim asks first, from any namespace.
        'creates a volume that names no claim',
        create(volume(`${A}-staging-data`, `/var/lib/k8s-data/${A}-staging`, A)),
        VOLUME_DENIAL,
    ],
    ['publishes a record that speaks for itself', create(record(A)), 'admitted'],
    [
        'publishes a record that speaks for a platform service',
        create(record('grafana')),
        `denied: a record in ${NS_A} speaks for ${A} alone`,
    ],
    ['routes a host to its own Service', create(route({ name: A, port: 3000 })), 'admitted'],
    [
        "routes a host to another namespace's Service",
        create(route({ name: 'grafana', namespace: 'platform-telemetry', port: 3000 })),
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
                { middleware: { name: 'platform-networking-rate-limit@kubernetescrd' } },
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
        'routes a host on the tunnel entrypoint',
        create(route({ name: A, port: 3000 }, { entryPoints: ['tunnel'] })),
        'admitted',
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
                { match: `Host(\`${HOST}\`) || Host(\`grafana.internal.jterrazz.com\`)` },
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
                { spec: { tls: { domains: [{ main: 'grafana.internal.jterrazz.com' }] } } },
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
        create(middleware({ forwardAuth: { address: 'http://grafana.platform-telemetry:3000' } })),
        MIDDLEWARE_DENIAL,
    ],
    [
        "forwards its route's requests to an address it names, in a chain",
        create(middleware({ chain: { middlewares: [{ name: 'security-headers@file' }] } })),
        MIDDLEWARE_DENIAL,
    ],
    ['fronts its own pods with a ClusterIP Service', create(service({})), 'admitted'],
    [
        'lets its pods reach the public internet, every private range left out',
        create(networkPolicy([{ to: [{ ipBlock: { cidr: '0.0.0.0/0', except: PRIVATE_RANGES } }] }])),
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
                                matchLabels: { 'kubernetes.io/metadata.name': 'platform-telemetry' },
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
        'lets its pods reach the internet with one private range left in',
        create(
            networkPolicy([
                { to: [{ ipBlock: { cidr: '0.0.0.0/0', except: PRIVATE_RANGES.slice(1) } }] },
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
                externalName: 'plan-postgres.platform-workspace.svc.cluster.local',
                type: 'ExternalName',
            }),
        ),
        SERVICE_DENIAL,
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
        create(binding('platform-telemetry', 'app-namespace-admin', `github:jterrazz/${A}`)),
        `denied: namespace platform-telemetry is not owned by ${A}`,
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
    [
        'creates a volume at the root of the node',
        create(volume(`${A}-data`, '/', A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume at another app's directory",
        create(volume(`${A}-data`, `/var/lib/k8s-data/${B}`, A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume inside another app's directory, under a name of its own",
        create(volume(`${A}-data`, `/var/lib/k8s-data/${B}/${A}`, A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume named after another app's instance",
        create(volume(`${B}-extra`, `/var/lib/k8s-data/${B}/extra`, A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        'creates a volume labelled as another unit',
        create(volume(`${A}-data`, `/var/lib/k8s-data/${A}`, A, { claimedIn: SHARED, unit: B })),
        VOLUME_DENIAL,
    ],
    [
        // hazard: the audit's first high. `a`'s name starts this instance's, which is not its own:
        // an app named `<a>-web` in `prod` owns it.
        'creates a volume at the directory of an app whose name starts with its own',
        create(
            volume(`${A}-web-prod-data`, `/var/lib/k8s-data/${A}-web-prod`, A, {
                claimedIn: `${A}-web-prod`,
            }),
        ),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume of its own for a claim of another app's namespace",
        create(
            volume(`${A}-staging-data`, `/var/lib/k8s-data/${A}-staging`, A, { claimedIn: NS_B }),
        ),
        VOLUME_DENIAL,
    ],
    [
        // hazard: the audit's first high, as its verifier restated it: named and placed as its
        // own, and claimed from the platform's namespace, whose data the directory would then be.
        'creates a volume of its own name for a claim of a platform namespace',
        create(
            volume(`${A}-staging-data`, `/var/lib/k8s-data/${A}-staging`, A, {
                claimedIn: 'platform-workspace',
            }),
        ),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume at a platform service's directory, for a claim of its own namespace",
        create(volume(`${A}-staging-data`, '/var/lib/k8s-data/plan/postgres', A, { claimedIn: NS_A })),
        VOLUME_DENIAL,
    ],
    [
        "deletes another app's volume",
        { args: ['delete', 'persistentvolume', `${B}-data`] },
        `denied: persistentvolumes ${B}-data must carry ${KEY}=${A}`,
    ],
    // outside: spwn-web, on the published `app` chart: every object that chart writes for it is
    // admitted as it is, and it stays an application like any other for everything else.
    ...Object.entries(SPWN_OBJECTS).map(
        ([what, manifest]): [string, Request, string] => [
            `is spwn-web, on the app chart, and writes ${what}`,
            { ...create(manifest), as: SPWN.app },
            'admitted',
        ],
    ),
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
        'reads the folder its name had on the app chart, which is spwn-web\'s allowance alone',
        create(infisicalSecret('own', { ...OWN, path: `/${A}` }, { secretType: 'Opaque' })),
        SECRET_DENIAL,
    ],
];

describe('policy', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the two repositories' namespaces and b's volume, then a request of `a` under its GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
