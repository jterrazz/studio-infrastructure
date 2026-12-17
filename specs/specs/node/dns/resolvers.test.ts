import { readFileSync } from 'node:fs';
import { describe, expect, test } from 'vitest';
import { parse } from 'yaml';

import { REPOSITORY_ROOT } from '../../__setup__/kubectl.ts';
import { onHost } from '../__setup__/shell.ts';

// value: per resolver and per type; one refusing upstream of two misses all of them at 2^-20.
const FRESH_NAMES = 10;

// value: a zone that answers any label, NOERROR or NXDOMAIN, and that no cache already holds.
const ZONE = 'example.com';

// outside: a YAML file of the tree, read as far as one key.
function declared(path: string, key: string): unknown {
    const file: unknown = parse(readFileSync(`${REPOSITORY_ROOT}${path}`, 'utf8'));

    return typeof file === 'object' && file !== null ? Reflect.get(file, key) : undefined;
}

function upstreams(): string[] {
    const servers = declared('src/ansible/inventories/group_vars/all/dns.yml', 'dns_upstreams');
    if (!Array.isArray(servers) || servers.length === 0) {
        throw new TypeError('group_vars/all/dns.yml declares no dns_upstreams');
    }

    return servers.map(String);
}

// invariant: the probe runs on the node from its stdin, so the request is its first line; a
// fresh random label per query, so neither CoreDNS's cache nor the resolver's answers for it.
function probe(servers: readonly string[]): string {
    return `REQUEST = ${JSON.stringify({ count: FRESH_NAMES, servers, zone: ZONE })}
import json, random, socket, string, struct

RCODES = {0: "NOERROR", 2: "SERVFAIL", 3: "NXDOMAIN", 5: "REFUSED"}

def ask(server, name, qtype):
    packet = struct.pack(">HHHHHH", random.randint(0, 65535), 0x0100, 1, 0, 0, 0)
    packet += b"".join(bytes([len(p)]) + p.encode() for p in name.split(".")) + b"\\0"
    packet += struct.pack(">HH", qtype, 1)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.settimeout(2)
        try:
            udp.sendto(packet, (server, 53))
            while True:
                answer = udp.recv(4096)
                if answer[:2] == packet[:2]:
                    return RCODES.get(answer[3] & 15, "RCODE" + str(answer[3] & 15))
        except OSError:
            return "TIMEOUT"

failures = {}
for server in REQUEST["servers"]:
    for _ in range(REQUEST["count"]):
        label = "".join(random.choices(string.ascii_lowercase, k=16))
        for qtype, kind in ((1, "A"), (28, "AAAA")):
            rcode = ask(server, label + "." + REQUEST["zone"], qtype)
            if rcode not in ("NOERROR", "NXDOMAIN"):
                key = server + " " + kind + " " + rcode
                failures[key] = failures.get(key, 0) + 1
print(json.dumps(failures, sort_keys=True))
`;
}

describe('resolvers', () => {
    test('kubelet hands CoreDNS and every pod the declared resolvers, and no search domain', async () => {
        // Given - the resolv.conf kubelet is pointed at, read as the node holds it
        const flag = await onHost(['grep', '-h', 'resolv-conf=', '/etc/rancher/k3s/config.yaml']);
        const path = /resolv-conf=(?<path>[^"\s]+)/u.exec(flag.stdout)?.groups?.path ?? '';
        const file = await onHost(['cat', path]);
        const lines = file.stdout.split('\n').map((line) => line.trim().split(/\s+/u));

        // Then - the declared resolvers alone, and no `search`: the host's carries the tailnet's, which CoreDNS cannot resolve and every pod's lookup would try first (docs/decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)
        expect({
            code: file.code,
            nameservers: lines.filter(([key]) => key === 'nameserver').map(([, value]) => value),
            path,
            search: lines.filter(([key]) => key === 'search' || key === 'domain'),
        }).toStrictEqual({
            code: 0,
            nameservers: upstreams(),
            path: declared('src/ansible/roles/node_k3s/defaults/main.yml', 'node_k3s_resolv_conf'),
            search: [],
        });
    });

    test('every declared resolver and CoreDNS answer fresh names, A and AAAA, without a refusal or a timeout', async () => {
        // Given - the cluster DNS address, beside the declared resolvers CoreDNS forwards to
        const service = await onHost([
            'k3s',
            'kubectl',
            '-n',
            'kube-system',
            'get',
            'service',
            'kube-dns',
            '-o',
            'jsonpath={.spec.clusterIP}',
        ]);
        const servers = [...upstreams(), service.stdout.trim()];

        // When - each answers fresh names from the node, the network the pods' queries leave by
        const answered = await onHost(['python3', '-'], probe(servers));
        const failures: unknown = JSON.parse(answered.stdout || 'null');

        // Then - none refused, failed or dropped: CoreDNS hands an upstream's REFUSED straight to the pod, and musl retries it into EAI_AGAIN (docs/decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)
        expect({ code: answered.code, failures }).toStrictEqual({
            code: 0,
            failures: {},
        });
    }, 180_000);
});
