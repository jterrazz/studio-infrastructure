import { describe, expect, test } from 'vitest';

import { onHost } from '../__setup__/shell.ts';

// invariant: only failed control names come back. No configuration or audit line leaves the host.
const controls = `
import os
from pathlib import Path
conf=Path("/etc/rancher/k3s/config.yaml")
config=[line.strip() for line in conf.read_text().splitlines()]
for flag in ("protect-kernel-defaults: true", '  - "streaming-connection-idle-timeout=5m"',
             '  - "terminated-pod-gc-threshold=100"', '  - "service-account-extend-token-expiration=false"',
             '  - "enable-admission-plugins=NodeRestriction,EventRateLimit"'):
    if flag.strip() not in config: print(flag)
for file in ("token", "config.yaml", "k3s.yaml"):
    stat=conf.with_name(file).stat()
    if stat.st_uid or stat.st_mode & 0o077: print(file)
for key, value in (("kernel/panic",10),("kernel/panic_on_oops",1),("vm/overcommit_memory",1),("vm/panic_on_oom",0)):
    if int((Path("/proc/sys") / key).read_text()) != value: print(key)
if not os.path.getsize("/var/lib/rancher/k3s/server/logs/audit.log"): print("empty audit file")
`;
describe('hardening', () => {
    test('the node enforces kernel settings, limits and file permissions', async () => {
        // Given - the settings the node role installs
        const result = await onHost(['python3', '-'], controls);
        // Then - every expected control is active on the node
        expect({ code: result.code, violations: result.stdout.trim() }).toStrictEqual({
            code: 0,
            violations: '',
        });
    });

    test('no release is pending or failed after deployment', async () => {
        // Given - Helm runs through the host connection that performed the upgrade
        const result = await onHost([
            'helm',
            '--kubeconfig=/etc/rancher/k3s/k3s.yaml',
            'list',
            '-A',
            '--failed',
            '--pending',
            '-q',
        ]);
        // Then - a failed query is distinct from an empty list
        expect({ code: result.code, releases: result.stdout.trim() }).toStrictEqual({
            code: 0,
            releases: '',
        });
    });
});
