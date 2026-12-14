import { afterAll, describe, expect, test } from 'vitest';

import { kubectl } from '../../__setup__/kubectl.ts';
import {
    A,
    appLabels,
    B,
    binding,
    chartRegistryTemplate,
    identity,
    infisicalSecret,
    KEY,
    middleware,
    namespace,
    NS_A,
    NS_B,
    OWN,
    PAIRED,
    PULL,
    pullReference,
    record,
    route,
    service,
    SHARED_LABELS,
    volume,
} from './__setup__/objects.ts';

// invariant: a shared app's namespace is the app's own name (ADR-023).
const SHARED = A;
const PULL_THROUGH_THE_CHART = pullReference(chartRegistryTemplate());
const PULL_OF_THE_PUSH_PASSWORD = pullReference('{{ .DOCKER_REGISTRY_PASSWORD.Value }}');
const SECRET_DENIAL = `denied: an app InfisicalSecret reads /applications/${A} in env test, or the registry pull pair, into its own namespace`;
const VOLUME_DENIAL =
    'denied: an app volume is <instance>-<volume>, a hostPath under /var/lib/k8s-data/<instance>, for an instance of its own app';
const ROUTE_DENIAL =
    'denied: an app route names Services and Middlewares of its own namespace only';
const ENTRYPOINT_DENIAL =
    "denied: an app route listens on websecure or tunnel, with the platform's TLS options";
const MIDDLEWARE_DENIAL = 'denied: an app Middleware strips a prefix or redirects, nothing else';
const SERVICE_DENIAL = 'denied: an app Service is a ClusterIP with no external address';
const NAMING_DENIAL =
    'denied: an app namespace is <app>-<environment>, or <app> when shared, as its studio.jterrazz.com/ labels state';

// invariant: the RoleBinding a's deploy grants itself, under its own name: its namespaced writes
// reach admission only through it.
const DEPLOY_BINDING = {
    ...binding(NS_A, 'app-namespace-admin', `github:jterrazz/${A}`),
    metadata: { name: 'contract-probe-deploy', namespace: NS_A },
};

const FIXTURES = [
    namespace(NS_A, { ...appLabels(A, 'test'), [KEY]: A }),
    DEPLOY_BINDING,
    namespace(SHARED, { ...SHARED_LABELS, [KEY]: A }),
    { ...DEPLOY_BINDING, metadata: { name: 'contract-probe-deploy', namespace: SHARED } },
    namespace(NS_B, { ...appLabels(B, 'test'), [KEY]: B }),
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
        'binds app-namespace-admin to itself in its own namespace',
        create(binding(NS_A, 'app-namespace-admin', `github:jterrazz/${A}`)),
        'admitted',
    ],
    [
        'creates a namespace labelled as itself',
        create(namespace(`${A}-next`, { ...appLabels(A, 'next'), [KEY]: A })),
        'admitted',
    ],
    [
        'creates a namespace named apart from the app and environment it states',
        create(namespace(`${B}-next`, { ...appLabels(A, 'next'), [KEY]: A })),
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
        create(namespace(`${B}-next`, { ...appLabels(B, 'next'), [KEY]: A })),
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
                namespace(`${PAIRED.app}-probe`, {
                    ...appLabels(PAIRED.app, 'probe'),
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
        "creates its volume at its instance's directory",
        create(volume(`${A}-data`, `/var/lib/k8s-data/${A}`, A)),
        'admitted',
    ],
    [
        "creates a second volume under its instance's directory",
        create(volume(`${A}-test-cache`, `/var/lib/k8s-data/${A}-test/cache`, A)),
        'admitted',
    ],
    [
        "creates its volume for a claim of its instance's namespace",
        create(volume(`${A}-test-data`, `/var/lib/k8s-data/${A}-test`, A, { claimedIn: NS_A })),
        'admitted',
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
            route({ name: A, port: 3000 }, { name: 'security-headers', namespace: 'kube-system' }),
        ),
        ROUTE_DENIAL,
    ],
    [
        "routes a host through another namespace's Middleware, named by its provider",
        create(
            route(
                { name: A, port: 3000 },
                { name: 'platform-networking-rate-limit@kubernetescrd' },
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
        create(route({ name: A, port: 3000 }, undefined, ['tunnel'])),
        'admitted',
    ],
    [
        "routes a host on an entrypoint of the platform's own",
        create(route({ name: A, port: 3000 }, undefined, ['metrics'])),
        ENTRYPOINT_DENIAL,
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
    ['fronts its own pods with a ClusterIP Service', create(service({})), 'admitted'],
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
        create(namespace(`${A}-stolen`, { ...appLabels(A, 'stolen'), [KEY]: B })),
        `denied: namespaces ${A}-stolen must carry ${KEY}=${A}`,
    ],
    [
        'creates its namespace with a privileged Pod Security label',
        create(
            namespace(`${A}-privileged`, {
                ...appLabels(A, 'privileged'),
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
        create(volume(`${A}-data`, '/', A)),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume at another app's directory",
        create(volume(`${A}-data`, `/var/lib/k8s-data/${B}`, A)),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume inside another app's directory, under a name of its own",
        create(volume(`${A}-data`, `/var/lib/k8s-data/${B}/${A}`, A)),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume named after another app's instance",
        create(volume(`${B}-extra`, `/var/lib/k8s-data/${B}/extra`, A)),
        VOLUME_DENIAL,
    ],
    [
        'creates a volume labelled as another unit',
        create(volume(`${A}-data`, `/var/lib/k8s-data/${A}`, A, { unit: B })),
        VOLUME_DENIAL,
    ],
    [
        // hazard: the audit's first high. `a`'s name starts this instance's, which is not its own:
        // an app named `<a>-web` in `prod` owns it.
        'creates a volume at the directory of an app whose name starts with its own',
        create(volume(`${A}-web-prod-data`, `/var/lib/k8s-data/${A}-web-prod`, A)),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume of its own for a claim of another app's namespace",
        create(volume(`${A}-test-data`, `/var/lib/k8s-data/${A}-test`, A, { claimedIn: NS_B })),
        VOLUME_DENIAL,
    ],
    [
        "deletes another app's volume",
        { args: ['delete', 'persistentvolume', `${B}-data`] },
        `denied: persistentvolumes ${B}-data must carry ${KEY}=${A}`,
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
