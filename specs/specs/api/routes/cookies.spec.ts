import { describe, expect, test } from 'vitest';

import { diagnose } from '../__setup__/connection.ts';
import { api } from '../api.specification.ts';

describe('cookies', () => {
    test.each([
        ['openpanel', '/api/trpc/auth.signOut'],
        ['paperclip', '/api/auth/sign-out'],
        ['kaneo', '/api/auth/sign-out'],
    ] as const)('%s keeps its cookies off sibling hosts', async (service, path) => {
        // Given - signing out without a session expires cookies without changing an account
        const host = `${service}.internal.jterrazz.com`;
        const origin = `https://${host}`;
        const { response, error } = await diagnose(
            async () =>
                await api.request(
                    `POST ${origin}${path}\norigin: ${origin}\ncontent-type: application/json\n\n{}`,
                ),
        );

        // Then - compare only attributes so a failure never prints a session value
        const cookies = response.headers['set-cookie'] ?? '';
        const domains = [...cookies.matchAll(/;\s*domain\s*=\s*\.?(?<host>[^;,\s]+)/giu)];
        expect(error ?? response.status).toBe(200);
        expect(cookies.length).toBeGreaterThan(0);
        expect(
            domains
                .map((match) => match.groups?.host?.toLowerCase())
                .filter((value) => value !== host),
        ).toStrictEqual([]);
    });
});
