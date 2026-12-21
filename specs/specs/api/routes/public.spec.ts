import { describe, expect, test } from 'vitest';

import { diagnose } from '../__setup__/connection.ts';
import { api, publicRoutes } from '../api.specification.ts';
import { contractGolden, exchange } from './__setup__/exchange.ts';

describe('public', () => {
    test.each(publicRoutes)(
        '$host answers $probe.method $probe.path as its contract says ($origin, $contract)',
        async (route) => {
            // Given - a public route, asked what its studio.jterrazz.com/smoke-* annotations say, through the Cloudflare tunnel
            const result = await diagnose(async () => await exchange(api, route));

            // Then - a status the contract accepts, and the Location it names; a redirect is the answer, never followed
            expect(
                result.error ??
                    /(?:^|;)\s*max-age=[1-9]\d*/iu.test(
                        result.response.headers['strict-transport-security'] ?? '',
                    ),
            ).toBe(true);
            expect(result.response).toMatch(contractGolden(route, result.response.status));
        },
    );
});
