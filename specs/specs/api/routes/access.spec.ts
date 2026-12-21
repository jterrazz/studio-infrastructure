import { describe, expect, test } from 'vitest';

import { access } from '../__setup__/access.ts';
import { diagnose } from '../__setup__/connection.ts';
import { api } from '../api.specification.ts';

describe('access', () => {
    test.each(access.filter(({ status }) => status !== 'tailnet'))(
        '$origin refuses $method $path without a session',
        async ({ host, method, path, status }) => {
            // Given - no credentials, no cookies and no redirect following
            const url = `https://${host}${path}`;
            const { response, error } = await diagnose(async () =>
                method === 'POST'
                    ? await api.request(`POST ${url}\ncontent-type: application/json\n\n{}`)
                    : await api.get(url),
            );

            // Then - only the expected status or the exact login redirect, without recording a body
            const login = response.headers.location === '/login';
            expect({ login, status: error ?? response.status }).toStrictEqual({
                login: status === 307,
                status,
            });
        },
    );
});
