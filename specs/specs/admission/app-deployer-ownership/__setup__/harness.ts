import { kubectl } from '../../../__setup__/kubectl.ts';
import {
    A,
    appLabels,
    B,
    binding,
    chartRegistryTemplate,
    identity,
    KEY,
    namespace,
    NS_A,
    NS_B,
    pullReference,
    SHARED_LABELS,
    volume,
} from './objects.ts';
import { SPWN } from './spwn-web.ts';

// invariant: a shared app's namespace is the app's own name (ADR-023).
export const SHARED = A;
export const PULL_THROUGH_THE_CHART = pullReference(chartRegistryTemplate());
export const PULL_OF_THE_PUSH_PASSWORD = pullReference('{{ .DOCKER_REGISTRY_PASSWORD.Value }}');
export const SECRET_DENIAL = `denied: an app InfisicalSecret reads /applications/${A} in env staging, or the registry pull pair, into its own namespace`;
export const VOLUME_DENIAL =
    'denied: an app volume is <instance>-<volume>, a hostPath under /var/lib/k8s-data/<instance>, claimed from the namespace of an instance of its own app';
export const ROUTE_DENIAL =
    'denied: an app route names Services and Middlewares of its own namespace only';
export const ENTRYPOINT_DENIAL =
    "denied: an app route listens on websecure or tunnel, with the platform's TLS options";
export const MIDDLEWARE_DENIAL =
    'denied: an app Middleware strips a prefix or redirects, nothing else';
export const SERVICE_DENIAL = 'denied: an app Service is a ClusterIP with no external address';
export const HOST_DENIAL = `denied: an app route is Host(\`<host>\`) with at most a PathPrefix, for a host the platform grants ${A} (charts/cluster, applicationHosts)`;
export const POLICY_DENIAL =
    'denied: an app NetworkPolicy dials named peers or the public internet, never a private address range (an app granted `records` also dials port 6443)';
// invariant: the API server's own refusal of a Record its schema judges (crds/record.yaml), before admission.
export const RECORD_INVALID = `refused: The Record "${A}" is invalid: `;
export const RESERVED_DENIAL = 'denied: an app namespace is never default, kube-* or platform-*';
export const NAMING_DENIAL =
    'denied: an app namespace is <app>-<environment>, or <app> when shared, as its studio.jterrazz.com/ labels state';

// invariant: a request is the kubectl arguments after the verb's own, and the manifest it sends, if any.
export type Request = { args: string[]; as?: string; manifest?: object };
// invariant: what an app repository does, the request it sends, and what admission answers.
export type Case = [string, Request, string];

export const create = (manifest: object): Request => ({ args: ['create', '-f', '-'], manifest });

// invariant: the RoleBinding a's deploy grants itself, under its own name: its namespaced writes
// reach admission only through it.
const DEPLOY_BINDING = {
    ...binding(NS_A, 'app-namespace-admin', `github:jterrazz/${A}`),
    metadata: { name: 'contract-probe-deploy', namespace: NS_A },
};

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

// invariant: admitted, the policy's own sentence when it denies, or the first line of any other refusal (RBAC's).
export async function outcomeOf({ args, as = A, manifest }: Request): Promise<string> {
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

export async function applyFixtures(): Promise<void> {
    const applied = await kubectl(['apply', '-f', '-'], FIXTURE_LIST);
    if (applied.code !== 0) {
        throw new Error(`the ownership fixtures did not apply, as admin: ${applied.stderr}`);
    }
}

// hazard: every file here shares the fixtures and removes them: `--no-file-parallelism` (Makefile, check.yaml).
export async function removeFixtures(): Promise<void> {
    await kubectl(['delete', '--ignore-not-found', '-f', '-'], FIXTURE_LIST);
}
