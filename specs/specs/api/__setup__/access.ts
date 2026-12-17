import { readFileSync } from 'node:fs';
import { parse } from 'yaml';

import { REPOSITORY_ROOT } from '../../__setup__/kubectl.ts';
import { routes } from '../api.specification.ts';

const file = `${REPOSITORY_ROOT}src/kubernetes/policy/private-routes.yaml`;
const gates: unknown = parse(readFileSync(file, 'utf8'));
const privateRoutes = routes.filter((route) => route.private);

if (
    privateRoutes.length === 0 ||
    typeof gates !== 'object' ||
    gates === null ||
    Object.keys(gates).toSorted().join(',') !==
        privateRoutes
            .map(({ origin }) => origin)
            .toSorted()
            .join(',')
) {
    throw new Error(
        'Every private route needs exactly one access contract, including smoke opt-outs',
    );
}

function fields(origin: string): unknown[] {
    const row: unknown = Object.getOwnPropertyDescriptor(gates, origin)?.value;
    if (!Array.isArray(row)) {
        throw new TypeError(origin);
    }
    return row;
}

/** One operation per live route, including routes that share a host. */
export const access = privateRoutes.map(({ host, origin }) => {
    const [method, path, status, location] = fields(origin);
    if (
        (method !== 'GET' && method !== 'POST') ||
        typeof path !== 'string' ||
        !path.startsWith('/') ||
        (status !== 401 && status !== 403 && status !== 307 && status !== 'tailnet') ||
        (status === 307 ? location !== '/login' : location !== undefined)
    ) {
        throw new TypeError(origin);
    }

    return { host, method, origin, path, status };
});
