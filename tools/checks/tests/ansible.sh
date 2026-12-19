#!/bin/bash
# invariant: run the installed Ansible callback twice against a stable local fixture, then introduce drift.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd src/ansible
echo "studio-infrastructure ansible_connection=local" >"$work/inventory"
cat >"$work/play.yml" <<'EOF'
- hosts: all
  gather_facts: false
  tasks:
    - ansible.builtin.debug:
        msg: fixture-canary
      changed_when: false
EOF
PYTHONPATH=../../tools/checks python3 -B - "$work" <<'PY'
from drift import check
from pathlib import Path
import sys
root = Path(sys.argv[1])
play = root / "play.yml"
args = str(play), str(root / "inventory")
assert check(*args) and check(*args)
play.write_text(play.read_text().replace("changed_when: false", "changed_when: true"))
assert not check(*args)
PY
