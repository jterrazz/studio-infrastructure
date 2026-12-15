import { infisicalSecret, PRIVATE_RANGES, PULL, pullReference, route, volume } from './objects.ts';

// outside: spwn-web is not this estate's to migrate: it deploys through the published `app` chart,
// and these are the objects that chart writes for it, shaped as the live cluster holds them
// (2026-12). hazard: temporary, the two that differ from the manifest chart's (a /<app> secrets
// folder, a volume that names no claim): charts/cluster, legacyChartApps.
export const SPWN = { app: 'spwn-web', host: 'spwn.sh', namespace: 'spwn-web-prod' };
export const SPWN_LABELS = {
    'app.kubernetes.io/name': SPWN.app,
    'studio.jterrazz.com/environment': 'prod',
};
const SPWN_DASHBOARD = {
    apiVersion: 'v1',
    data: { 'spwn-web.json': '{}' },
    kind: 'ConfigMap',
    metadata: {
        labels: { ...SPWN_LABELS, grafana_dashboard: '1' },
        name: 'spwn-web-dashboard',
        namespace: SPWN.namespace,
    },
};

// invariant: DNS, then the public internet with every private range left out; Traefik's namespace in.
const SPWN_POLICY = {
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
};

const SPWN_SERVICE = {
    apiVersion: 'v1',
    kind: 'Service',
    metadata: { labels: SPWN_LABELS, name: SPWN.app, namespace: SPWN.namespace },
    spec: {
        ports: [{ port: 80, targetPort: 3000 }],
        selector: { 'app.kubernetes.io/name': SPWN.app },
        type: 'ClusterIP',
    },
};

const SPWN_WORKLOAD = {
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
                    },
                ],
            },
        },
    },
};

const RESYNC = { inNamespace: SPWN.namespace, spec: { syncConfig: { resyncInterval: '60s' } } };

// invariant: named by what each is, which the test's title reads.
export const spwnObjects = (registryTemplate: string): Record<string, object> => ({
    'a volume that names no claim, as the app chart writes one': volume(
        'spwn-web-prod-data',
        '/var/lib/k8s-data/spwn-web-prod',
        SPWN.app,
    ),
    'its dashboard': SPWN_DASHBOARD,
    'its network policy': SPWN_POLICY,
    'its registry pull pair': infisicalSecret(
        'spwn-web-registry-infisical',
        PULL,
        { ...pullReference(registryTemplate), secretName: 'registry-credentials' },
        RESYNC,
    ),
    'its route, on the tunnel': route(
        { name: SPWN.app, port: 80 },
        { entryPoints: ['tunnel'], inNamespace: SPWN.namespace, match: `Host(\`${SPWN.host}\`)` },
    ),
    'its secrets, from the folder the app chart reads': infisicalSecret(
        'spwn-web-infisical',
        { env: 'prod', path: `/${SPWN.app}`, project: 'studio-infrastructure' },
        { secretType: 'Opaque' },
        RESYNC,
    ),
    'its Service, on port 80': SPWN_SERVICE,
    'its workload': SPWN_WORKLOAD,
});
