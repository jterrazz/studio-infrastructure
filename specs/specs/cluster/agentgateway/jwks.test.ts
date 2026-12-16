import { readFile } from 'node:fs/promises';
import { describe, expect, test } from 'vitest';

import { kubectl, REPOSITORY_ROOT } from '../../__setup__/kubectl.ts';

type Jwks = { keys: { kid: string; n: string }[] };

// invariant: a JWKS as far as the comparison reads one: keys, each with a kid and a modulus.
function asJwks(text: string): Jwks {
    const value: unknown = JSON.parse(text);
    const keys: unknown =
        typeof value === 'object' && value !== null && 'keys' in value ? value.keys : undefined;
    if (!Array.isArray(keys)) {
        throw new TypeError('not a JWKS: no `keys` array');
    }

    return {
        keys: keys.map((key: unknown) => {
            const record = typeof key === 'object' && key !== null ? key : {};
            const kid = 'kid' in record && typeof record.kid === 'string' ? record.kid : '';
            const n = 'n' in record && typeof record.n === 'string' ? record.n : '';

            return { kid, n };
        }),
    };
}

const CONFIG = `${REPOSITORY_ROOT}src/kubernetes/services/ai/agentgateway/upstream/config.yaml`;

// invariant: the one JWKS of the file, the line under `jwks: |-` (upstream/config.yaml).
function committedJwks(config: string): Jwks {
    const match = /jwks: \|-\r?\n\s+(?<json>\{.*\})\s*$/mu.exec(config);
    if (match?.groups?.json === undefined) {
        throw new Error('upstream/config.yaml holds no inline JWKS under `jwks: |-`');
    }

    return asJwks(match.groups.json);
}

const keysOf = ({ keys }: Jwks): string[] => keys.map(({ kid, n }) => `${kid}:${n}`).toSorted();

const TIER = 'studio.jterrazz.com/tier';

// hazard: the committed JWKS is production's. The upgrade test's k3d cluster deploys no app and signs
// with its own key, so there the comparison would only say it is not production; a cluster that
// runs an application is the one the key was read from, and judges it.
async function runsAnApplication(): Promise<boolean> {
    const namespaces = await kubectl([
        'get',
        'namespaces',
        '-l',
        `${TIER} in (app,application)`,
        '-o',
        'name',
    ]);
    expect(namespaces.code).toBe(0);

    return namespaces.stdout.trim() !== '';
}

describe('jwks', () => {
    test("the JWKS the gateway judges clients against is the cluster's signing key", async (context) => {
        // Given - the key the API server signs ServiceAccount tokens with, and the one the gateway's config holds
        if (!(await runsAnApplication())) {
            context.skip();
        }
        const live = await kubectl(['get', '--raw', '/openid/v1/jwks']);
        const committed = committedJwks(await readFile(CONFIG, 'utf8'));

        // Then - the same: a cluster rebuilt without its service.key signs with another, and every MCP client gets 401 (ADR-038)
        expect(live.code).toBe(0);
        expect(keysOf(committed)).toStrictEqual(keysOf(asJwks(live.stdout)));
    });
});
