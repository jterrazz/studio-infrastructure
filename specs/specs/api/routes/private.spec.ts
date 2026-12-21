import { describe, expect, test } from 'vitest';

import { diagnose } from '../__setup__/connection.ts';
import { api, privateRoutes } from '../api.specification.ts';
import { contractGolden, exchange } from './__setup__/exchange.ts';

describe('private', () => {
    test.each(privateRoutes)(
        '$host answers $probe.method $probe.path as its contract says, from the tailnet ($origin, $contract)',
        async (route) => {
            // Given - a tailnet-only route, asked what its studio.jterrazz.com/smoke-* annotations say, from a machine on the tailnet
            const result = await diagnose(async () => await exchange(api, route));

            // Then - a status the contract accepts, and the Location it names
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
