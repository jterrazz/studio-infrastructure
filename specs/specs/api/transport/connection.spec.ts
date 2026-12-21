import { once } from 'node:events';
import { createServer } from 'node:net';
import { describe, expect, test } from 'vitest';

import { diagnose } from '../__setup__/connection.ts';
import { api } from '../api.specification.ts';

describe('connection', () => {
    test.each(['http', 'https'])('%s keeps the original disconnect error', async (scheme) => {
        // Given - a local peer that closes after the first bytes of the request or handshake
        await using server = createServer((socket) => {
            socket.once('data', () => {
                socket.end();
            });
        });
        server.listen(0, '127.0.0.1');
        await once(server, 'listening');
        const address = server.address();
        if (address === null || typeof address === 'string') {
            throw new Error('Expected a TCP listener');
        }

        // When - the deployed transport classifies the failure
        const result = await diagnose(
            async () => await api.get(`${scheme}://127.0.0.1:${String(address.port)}/`),
        );

        // Then - the classification stays intact and the assertion can show the Node error
        expect(result.response.status).toBe(0);
        expect(result.response).toMatch('unreachable: reset');
        expect(result.error).toMatch(/^ECONNRESET .+/u);
    });

    test('a refused connection names its error without the address it dialled', async () => {
        // Given - a local port nothing listens on any more
        const server = createServer();
        server.listen(0, '127.0.0.1');
        await once(server, 'listening');
        const address = server.address();
        if (address === null || typeof address === 'string') {
            throw new Error('Expected a TCP listener');
        }
        server.close();
        await once(server, 'close');

        // Then - the code survives and the address does not
        const { error } = await diagnose(
            async () => await api.get(`http://127.0.0.1:${String(address.port)}/`),
        );
        expect(error).toMatch(/^ECONNREFUSED .*\[address\]/u);
        expect(error).not.toContain('127.0.0.1');
    });
});
