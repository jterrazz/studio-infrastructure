import { describe, expect, test } from 'vitest';

import { kubectl } from '../../__setup__/kubectl.ts';

// invariant: every case is a server-side dry run in agents-node-exporter, whose Pod Security level is
// privileged: what refuses there is the host-access policy alone, and nothing is written.
type Probe = { container?: object; serviceAccount: string; spec?: object };

const pod = ({ container = {}, serviceAccount, spec = {} }: Probe): object => ({
    apiVersion: 'v1',
    kind: 'Pod',
    metadata: {
        name: 'host-access-probe',
        namespace: serviceAccount === 'node-logs' ? 'agents-node-logs' : 'agents-node-exporter',
    },
    spec: {
        containers: [{ image: 'busybox:1.38', name: 'probe', ...container }],
        serviceAccountName: serviceAccount,
        ...spec,
    },
});

async function outcomeOf(probe: Probe): Promise<string> {
    const outcome = await kubectl(
        ['create', '-f', '-', '--dry-run=server'],
        JSON.stringify(pod(probe)),
    );
    if (outcome.code === 0) {
        return 'admitted';
    }
    const denied = /denied request: (?<reason>.+)$/mu.exec(outcome.stderr)?.groups?.reason;

    return denied === undefined ? `refused: ${outcome.stderr.trim()}` : `denied: ${denied}`;
}

const DENIED =
    'denied: pod host-access-probe asks for host access, which only node-exporter and node-logs in their own namespaces may have';

const CASES: [string, Probe, string][] = [
    [
        'an ordinary pod takes the host network',
        { serviceAccount: 'default', spec: { hostNetwork: true } },
        DENIED,
    ],
    [
        'any other pod mounts the node root',
        {
            serviceAccount: 'default',
            spec: { volumes: [{ hostPath: { path: '/' }, name: 'root' }] },
        },
        DENIED,
    ],
    [
        'any other pod runs privileged',
        { container: { securityContext: { privileged: true } }, serviceAccount: 'default' },
        DENIED,
    ],
    [
        'the log collector reads the node logs',
        {
            serviceAccount: 'node-logs',
            spec: { volumes: [{ hostPath: { path: '/var/log' }, name: 'logs' }] },
        },
        'admitted',
    ],
    [
        'node-exporter takes the host network',
        { serviceAccount: 'node-exporter', spec: { hostNetwork: true } },
        'admitted',
    ],
    [
        'the log reader cannot mount the node root',
        {
            serviceAccount: 'node-logs',
            spec: { volumes: [{ hostPath: { path: '/' }, name: 'root' }] },
        },
        DENIED,
    ],
    [
        'the log reader cannot write the source files',
        {
            container: { volumeMounts: [{ mountPath: '/var/log', name: 'logs' }] },
            serviceAccount: 'node-logs',
            spec: { volumes: [{ hostPath: { path: '/var/log' }, name: 'logs' }] },
        },
        DENIED,
    ],
    [
        'the exporter cannot request a privileged container',
        { container: { securityContext: { privileged: true } }, serviceAccount: 'node-exporter' },
        DENIED,
    ],
    [
        'the exporter cannot share host IPC',
        { serviceAccount: 'node-exporter', spec: { hostIPC: true } },
        DENIED,
    ],
    [
        'a privileged init container cannot borrow the exporter exception',
        {
            serviceAccount: 'node-exporter',
            spec: {
                initContainers: [
                    { image: 'busybox', name: 'init', securityContext: { privileged: true } },
                ],
            },
        },
        DENIED,
    ],
    [
        'the log reader cannot join the host PID namespace',
        { serviceAccount: 'node-logs', spec: { hostPID: true } },
        DENIED,
    ],
    ['an ordinary pod is untouched', { serviceAccount: 'default' }, 'admitted'],
];

describe('policy', () => {
    test.each(CASES)('%s', async (_title, probe, expected) => {
        // Given - a pod in the agent namespace, asking for what the case names

        // When - the API server admits or refuses it
        const outcome = await outcomeOf(probe);

        // Then - only the two named node agents may touch the node
        expect(outcome).toBe(expected);
    });
});
