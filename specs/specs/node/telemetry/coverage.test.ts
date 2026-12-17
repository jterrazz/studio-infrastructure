import { describe, expect, test } from 'vitest';

import { onHost } from '../__setup__/shell.ts';

interface Published {
    items: {
        metadata: { name: string; namespace: string };
        spec: { checks: { name: string }[] };
    }[];
}

interface Samples {
    data: { result: { metric: { check: string; namespace: string; unit: string } }[] };
}

// invariant: the deployment already reaches the node. The daily reader never needs a Service proxy grant.
const QUERY = `/api/v1/namespaces/telemetry-victoria-metrics/services/victoria-metrics:8428/proxy/api/v1/query?query=${encodeURIComponent(
    'count by (namespace,unit,check) (time() - timestamp(studio_check_success) < 180)',
)
    .replaceAll('(', '%28')
    .replaceAll(')', '%29')}`;

describe('coverage', () => {
    test('every published check has a fresh prober sample', async () => {
        // Given - the checks every owner delivered, including checks derived from routes
        const records = await onHost([
            'k3s',
            'kubectl',
            'get',
            'records.studio.jterrazz.com',
            '--all-namespaces',
            '-o',
            'json',
        ]);
        expect(records.code).toBe(0);
        const published: unknown = JSON.parse(records.stdout);
        if (!isPublished(published)) {
            throw new Error('Expected a Record list');
        }
        const expected = published.items
            .flatMap(({ metadata, spec }) =>
                spec.checks.map(({ name }) => [metadata.namespace, metadata.name, name].join('/')),
            )
            .toSorted();
        expect(expected.length).toBeGreaterThan(0);

        // When - allow discovery, one complete cycle and a scrape after a rollout
        await expect
            .poll(
                async () => {
                    const response = await onHost(['k3s', 'kubectl', 'get', '--raw', QUERY]);
                    expect(response.code).toBe(0);
                    const samples: unknown = JSON.parse(response.stdout);
                    if (!isSamples(samples)) {
                        throw new Error('Expected a VictoriaMetrics vector');
                    }

                    // Then - exact identities, even if a replacement kept the total unchanged
                    return samples.data.result
                        .map(({ metric }) =>
                            [metric.namespace, metric.unit, metric.check].join('/'),
                        )
                        .toSorted();
                },
                { interval: 10_000, timeout: 240_000 },
            )
            .toStrictEqual(expected);
    }, 255_000);
});

function isPublished(value: unknown): value is Published {
    return (
        typeof value === 'object' &&
        value !== null &&
        'items' in value &&
        Array.isArray(value.items)
    );
}

function isSamples(value: unknown): value is Samples {
    return (
        typeof value === 'object' &&
        value !== null &&
        'data' in value &&
        typeof value.data === 'object' &&
        value.data !== null &&
        'result' in value.data &&
        Array.isArray(value.data.result)
    );
}
