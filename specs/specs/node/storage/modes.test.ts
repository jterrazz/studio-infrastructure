import { describe, expect, test } from 'vitest';

import { onHost } from '../__setup__/shell.ts';

// invariant: /srv/studio/volumes is the link into the Mac's data root (roles/node_storage); its parent is
// that root, which holds every volume, the snapshots and the dumps.
const DATA_ROOT = '/srv/studio/volumes/..';
// hazard: hand-synced with services/ai/cli-proxy-api/manifest.yaml, storage.data.path.
const MODEL_LOGIN = '/srv/studio/volumes/services/ai/cli-proxy-api/data';

describe('modes', () => {
    test('the volume link points into the Mac data directory', async () => {
        // Given - the path the node resolves through the Mac share
        const link = await onHost(['readlink', '-e', '/srv/studio/volumes']);

        // Then - only the account name varies between Macs
        expect(link.code).toBe(0);
        expect(link.stdout.trim()).toMatch(
            /^\/mnt\/mac\/Users\/[^/]+\/\.local\/share\/studio-infrastructure\/volumes$/u,
        );
    });

    test("the Mac data root is its owner's alone", async () => {
        // Given - the mode the node reads through the Mac share (roles/node_storage keeps it)
        const root = await onHost(['stat', '-L', '-c', '%a', DATA_ROOT]);

        // Then - 0700: no other account of the Mac reads a volume, a snapshot or a dump
        expect({ code: root.code, mode: root.stdout.trim() }).toStrictEqual({
            code: 0,
            mode: '700',
        });
    });

    test("the model login's files are their owner's alone", async () => {
        // Given - modes alone, with no account names or contents in the output
        const listing = await onHost([
            'find',
            MODEL_LOGIN,
            '-maxdepth',
            '1',
            '-type',
            'f',
            '-printf',
            '%m,',
        ]);

        // When - count missing or unexpected permissions, including a mode too restrictive to refresh
        const modes = listing.stdout.split(',').filter(Boolean);

        // Then - there is a login and every file belongs to its owner alone
        expect({
            code: listing.code,
            missing: modes.length === 0,
            unexpected: modes.filter((mode) => mode !== '600').length,
        }).toStrictEqual({ code: 0, missing: false, unexpected: 0 });
    });
});
