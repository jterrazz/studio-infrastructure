import { afterAll, describe, expect, test } from 'vitest';

import { applyFixtures, create, outcomeOf, removeFixtures } from './__setup__/harness.ts';
import { A, NS_A } from './__setup__/objects.ts';

const digest = `sha256:${'a'.repeat(64)}`;
const own = `registry.internal.jterrazz.com/${A}`;
const pinned = `${own}@${digest}`;
const denied = 'denied: every app container needs its own registry image pinned by digest';
const labels = { app: A };

afterAll(removeFixtures);

describe('images', () => {
    test.each([
        ['accepts the app digest', pinned, pinned, 'admitted'],
        ['rejects a mutable tag', `${own}:latest`, pinned, denied],
        ['rejects a short digest', `${own}@sha256:abc`, pinned, denied],
        ['rejects another registry', `example.org/${A}@${digest}`, pinned, denied],
        ['rejects another repository', `${own}-other@${digest}`, pinned, denied],
        ['checks init containers', pinned, `${own}:latest`, denied],
    ] as const)('%s', async (_, image, init, expected) => {
        // Given - an otherwise valid Deployment in the repository's namespace
        await applyFixtures();
        const request = create({
            apiVersion: 'apps/v1',
            kind: 'Deployment',
            metadata: { name: A, namespace: NS_A },
            spec: {
                selector: { matchLabels: labels },
                template: {
                    metadata: { labels },
                    spec: {
                        containers: [{ image, name: 'app' }],
                        initContainers: [{ image: init, name: 'init' }],
                    },
                },
            },
        });

        // Then - admission checks both images before the controller creates a pod
        await expect(outcomeOf(request)).resolves.toBe(expected);
    });
});
