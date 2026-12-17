import { readFileSync } from 'node:fs';
import { describe, expect, test } from 'vitest';

import { onHost } from '../__setup__/shell.ts';

// invariant: only failed control names come back. No configuration or audit line leaves the host.
const controls = readFileSync(new URL('controls.py', import.meta.url), 'utf8');

describe('hardening', () => {
    test('the node enforces kernel settings, limits and file permissions', async () => {
        // Given - the settings the node role installs
        const result = await onHost(['python3', '-'], controls);
        // Then - every expected control is active on the node
        expect({ code: result.code, violations: result.stdout.trim() }).toStrictEqual({
            code: 0,
            violations: '',
        });
    });

    test('no release is pending or failed after deployment', async () => {
        // Given - Helm runs through the host connection that performed the upgrade
        const result = await onHost([
            'helm',
            '--kubeconfig=/etc/rancher/k3s/k3s.yaml',
            'list',
            '-A',
            '--failed',
            '--pending',
            '-q',
        ]);
        // Then - a failed query is distinct from an empty list
        expect({ code: result.code, releases: result.stdout.trim() }).toStrictEqual({
            code: 0,
            releases: '',
        });
    });

    test('the running API admits the controls and refuses each changed object by the expected rule', async () => {
        // Given - the same object before and after each mutation, submitted only as server dry runs
        const script = readFileSync(new URL('admission.py', import.meta.url), 'utf8');
        const result = await onHost(['python3', '-'], script);

        // Then - RBAC, schema errors and transport failures cannot stand in for admission
        expect({ code: result.code, violations: result.stdout.trim() }).toStrictEqual({
            code: 0,
            violations: '',
        });
    });
});
