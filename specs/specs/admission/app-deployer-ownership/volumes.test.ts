import { afterAll, describe, expect, test } from 'vitest';

import {
    applyFixtures,
    create,
    outcomeOf,
    removeFixtures,
    SHARED,
    VOLUME_DENIAL,
} from './__setup__/harness.ts';
import type { Case } from './__setup__/harness.ts';
import { A, B, KEY, NS_A, NS_B, volume } from './__setup__/objects.ts';

const CASES: Case[] = [
    [
        "creates its shared instance's volume, for a claim of that namespace",
        create(volume(`${A}-data`, `/srv/studio/volumes/${A}`, A, { claimedIn: SHARED })),
        'admitted',
    ],
    [
        "creates a second volume under its instance's directory",
        create(
            volume(`${A}-staging-cache`, `/srv/studio/volumes/${A}-staging/cache`, A, {
                claimedIn: NS_A,
            }),
        ),
        'admitted',
    ],
    [
        "creates its volume for a claim of its instance's namespace",
        create(
            volume(`${A}-staging-data`, `/srv/studio/volumes/${A}-staging`, A, { claimedIn: NS_A }),
        ),
        'admitted',
    ],
    [
        // hazard: an unclaimed volume is bound by whichever claim asks first, from any namespace.
        'creates a volume that names no claim',
        create(volume(`${A}-staging-data`, `/srv/studio/volumes/${A}-staging`, A)),
        VOLUME_DENIAL,
    ],
    [
        'creates a volume at the root of the node',
        create(volume(`${A}-data`, '/', A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume at another app's directory",
        create(volume(`${A}-data`, `/srv/studio/volumes/${B}`, A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume inside another app's directory, under a name of its own",
        create(volume(`${A}-data`, `/srv/studio/volumes/${B}/${A}`, A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume named after another app's instance",
        create(volume(`${B}-extra`, `/srv/studio/volumes/${B}/extra`, A, { claimedIn: SHARED })),
        VOLUME_DENIAL,
    ],
    [
        'creates a volume labelled as another unit',
        create(volume(`${A}-data`, `/srv/studio/volumes/${A}`, A, { claimedIn: SHARED, unit: B })),
        VOLUME_DENIAL,
    ],
    [
        // hazard: the audit's first high. `a`'s name starts this instance's, which is not its own:
        // an app named `<a>-web` in `prod` owns it.
        'creates a volume at the directory of an app whose name starts with its own',
        create(
            volume(`${A}-web-prod-data`, `/srv/studio/volumes/${A}-web-prod`, A, {
                claimedIn: `${A}-web-prod`,
            }),
        ),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume of its own for a claim of another app's namespace",
        create(
            volume(`${A}-staging-data`, `/srv/studio/volumes/${A}-staging`, A, { claimedIn: NS_B }),
        ),
        VOLUME_DENIAL,
    ],
    [
        // hazard: the audit's first high, as its verifier restated it: named and placed as its
        // own, and claimed from the platform's namespace, whose data the directory would then be.
        'creates a volume of its own name for a claim of a platform namespace',
        create(
            volume(`${A}-staging-data`, `/srv/studio/volumes/${A}-staging`, A, {
                claimedIn: 'services-workspace',
            }),
        ),
        VOLUME_DENIAL,
    ],
    [
        "creates a volume at a platform service's directory, for a claim of its own namespace",
        create(
            volume(`${A}-staging-data`, '/srv/studio/volumes/services/workspace/plan/postgres', A, { claimedIn: NS_A }),
        ),
        VOLUME_DENIAL,
    ],
    [
        "deletes another app's volume",
        { args: ['delete', 'persistentvolume', `${B}-data`] },
        `denied: persistentvolumes ${B}-data must carry ${KEY}=${A}`,
    ],
];

afterAll(removeFixtures);

describe('volumes', () => {
    test.each(CASES)('an app repository that %s', async (_, request, expected) => {
        // Given - the fixture namespaces and b's volume, then a request under a repository's GitHub OIDC identity
        await applyFixtures();
        const outcome = await outcomeOf(request);

        // Then - what the app-deployer-ownership policy and RBAC answer
        expect(outcome).toBe(expected);
    });
});
