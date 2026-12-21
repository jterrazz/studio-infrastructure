import type { ExchangeResult } from '@jterrazz/test';
import { AsyncLocalStorage } from 'node:async_hooks';
import { subscribe, unsubscribe } from 'node:diagnostics_channel';
import { errorMonitor, EventEmitter } from 'node:events';

const active = new AsyncLocalStorage<{ message?: string }>();

// outside: @jterrazz/test reduces socket and request errors to unreachable categories.
function observe(event: unknown): void {
    const current = active.getStore();
    if (current === undefined || event === null || typeof event !== 'object') {
        return;
    }
    const source =
        'socket' in event ? event.socket : 'request' in event ? event.request : undefined;
    if (source instanceof EventEmitter) {
        source.once(errorMonitor, (error: NodeJS.ErrnoException) => {
            // hazard: CI logs are public, and Node names the private address it dialled.
            current.message ??= [error.code, error.message]
                .filter(Boolean)
                .join(' ')
                .replaceAll(/\b(?:\d{1,3}\.){3}\d{1,3}\b/gu, '[address]');
        });
    }
}

/** Keep the original error for the assertion without changing the exchange verdict. */
export async function diagnose(send: () => PromiseLike<ExchangeResult>) {
    const current: { message?: string } = {};
    subscribe('net.client.socket', observe);
    subscribe('http.client.request.start', observe);
    try {
        const { response, tls } = await active.run(current, async () => await send());
        return {
            response,
            tls,
            error:
                response.unreachable === undefined
                    ? undefined
                    : (current.message ?? response.unreachable),
        };
    } finally {
        unsubscribe('net.client.socket', observe);
        unsubscribe('http.client.request.start', observe);
    }
}
