import { describe, expect, test } from 'vitest';

import { onHost } from '../__setup__/shell.ts';

// invariant: /var/lib/k8s-data is the link into the Mac's data root (roles/base); its parent is
// that root, which holds every volume, the snapshots and the dumps.
const DATA_ROOT = '/var/lib/k8s-data/..';
// hazard: hand-synced with services/ai/cli-proxy-api/manifest.yaml, storage.data.path.
const MODEL_LOGIN = '/var/lib/k8s-data/studio-intelligence';

describe('modes', () => {
    test("the Mac data root is its owner's alone", async () => {
        // Given - the mode the node reads through the Mac share (roles/base keeps it)
        const root = await onHost(['stat', '-L', '-c', '%a', DATA_ROOT]);

        // Then - 0700: no other account of the Mac reads a volume, a snapshot or a dump
        expect({ code: root.code, mode: root.stdout.trim() }).toStrictEqual({
            code: 0,
            mode: '700',
        });
    });

    test("the model login's files are their owner's alone", async () => {
        // Given - every file at the top of cli-proxy-api's volume a group or others may touch, one `x` each so no file name (an account's address) reaches a log
        const open = await onHost([
            'find',
            MODEL_LOGIN,
            '-maxdepth',
            '1',
            '-type',
            'f',
            '-perm',
            '/077',
            '-printf',
            'x',
        ]);

        // Then - none: the OAuth files are 0600 (roles/base puts back a login written otherwise)
        expect({ code: open.code, open: open.stdout.length }).toStrictEqual({ code: 0, open: 0 });
    });
});
