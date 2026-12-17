import { Ajv } from 'ajv';
import { readFileSync } from 'node:fs';
import { describe, expect, test } from 'vitest';

import { REPOSITORY_ROOT } from '../../__setup__/kubectl.ts';

describe('manifest', () => {
    test('the schema compiles in strict mode and rejects an unknown field', () => {
        // Given - the schema as shipped in the chart
        const base = `${REPOSITORY_ROOT}src/kubernetes/charts/manifest/`;
        const schema: unknown = JSON.parse(readFileSync(`${base}values.schema.json`, 'utf8'));
        if (typeof schema !== 'object' || schema === null) {
            throw new TypeError('Expected a JSON schema');
        }
        const validate = new Ajv({ strict: true }).compile(schema);
        // When - an otherwise valid unit gains a field the chart cannot consume
        const host = {
            apiVersion: 'studio.jterrazz.com/v2',
            kind: 'Host',
            identity: { name: 'host', title: 'Host', description: 'The node.' },
        };
        // Then - only the declared shape passes
        expect([validate(host), validate({ ...host, undeclared: true })]).toStrictEqual([
            true,
            false,
        ]);
    });
});
