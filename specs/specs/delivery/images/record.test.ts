import { describe, expect, test } from 'vitest';

import { kubectlList } from '../../__setup__/kubectl.ts';
import type { KubeObject } from '../../__setup__/kubectl.ts';

type Release = KubeObject & {
    spec: { kind: string; workloads?: { image: string; kind: string; name: string }[] };
};
type Pod = { containers: { image: string }[]; initContainers?: { image: string }[] };
type Controller = KubeObject & {
    spec: { template?: { spec: Pod }; jobTemplate?: { spec: { template: { spec: Pod } } } };
};

describe('record', () => {
    test('every application controller and startup task runs the digest in its Record', async () => {
        // Given - the release inventory and the workloads installed by Helm
        const inventory = await kubectlList<Release>([
            'records.studio.jterrazz.com',
            '--all-namespaces',
        ]);
        const apps = inventory.items.filter((item) => item.spec.kind === 'Application');
        const releases = apps.flatMap(({ metadata, spec }) =>
            (spec.workloads ?? []).map((w) => ({ ...w, namespace: metadata.namespace })),
        );
        expect(apps.length).toBeGreaterThan(0);
        expect(releases.length).toBeGreaterThanOrEqual(apps.length);

        // When - compare each controller by namespace, name and kind
        const mismatches: string[] = [];
        for (const [kind, resource] of [
            ['Deployment', 'deployments'],
            ['CronJob', 'cronjobs'],
        ] as const) {
            const listed = await kubectlList<Controller>([resource, '--all-namespaces']);
            const violations = releases
                .filter((w) => w.kind === kind)
                .filter((w) => {
                    const entry = listed.items.find(
                        ({ metadata }) =>
                            metadata.name === w.name && metadata.namespace === w.namespace,
                    );
                    const pod =
                        entry?.spec.template?.spec ?? entry?.spec.jobTemplate?.spec.template.spec;
                    return (
                        !pod ||
                        !/@sha256:[a-f0-9]{64}$/u.test(w.image) ||
                        [...pod.containers, ...(pod.initContainers ?? [])].some(
                            (container) => container.image !== w.image,
                        )
                    );
                })
                .map((w) => `${w.namespace}/${w.name}`);
            mismatches.push(...violations);
        }
        // Then - report only object identities
        expect(mismatches).toStrictEqual([]);
    });
});
