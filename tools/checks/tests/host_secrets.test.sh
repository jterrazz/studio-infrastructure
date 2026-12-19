#!/usr/bin/env bash
# invariant: unit ownership wins even if someone also edits the host allow-list.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
from unittest.mock import patch
import host_secrets as guard

with patch.object(guard, "live_keys", return_value={"HOST_KEY"}), \
     patch.object(guard, "units", return_value=[]), \
     patch.object(guard, "read") as read:
    inventory = read.return_value = dict(
        infisical_project="fixture", infisical_environment="prod",
        infisical_host_keys=["HOST_KEY"], infisical_secrets=[]
    )
    guard.main()

    def rejected(expected):
        try:
            guard.main()
        except SystemExit as error:
            assert expected in str(error)
        else:
            raise AssertionError(expected)

    guard.live_keys.return_value = {"UNKNOWN"}
    rejected("UNKNOWN")
    guard.live_keys.return_value = set()
    inventory["infisical_secrets"] = [{"path": "/host", "key": "UNIT_KEY"}]
    rejected("UNIT_KEY")
    inventory["infisical_secrets"] = []
    guard.units.return_value = [
        {"kind": "Service", "runtime": {"api": {"secrets": ["HOST_KEY"]}}}
    ]
    rejected("HOST_KEY")
PY
