#!/bin/bash
# invariant: validation completes for every instance before any dispatch is possible.
set -euo pipefail
python3 - "$(dirname "$0")/../redeploy-apps.py" <<'PY'
import copy
import runpy
import sys
import unittest
from unittest.mock import patch

verify = runpy.run_path(sys.argv[1])["verify"]
repo = "example/app"
image = "registry/app"
policy = {f"app-{env}": (repo, env, mode, image) for env, mode in [("prod", "release"), ("staging", "push")]}
fleet = {
    ns: dict(repository=repo, environment=env, image=image + "@sha256:" + "a"*64,
             sha="b"*40, ref="main" if mode == "push" else "v1.0.0", run="42")
    for ns, (_, env, mode, _) in policy.items()
}


class Recovery(unittest.TestCase):
    def test_channels(self):
        with patch.dict(verify.__globals__, api=lambda *_: {"sha": "b"*40}):
            self.assertEqual(verify(fleet, policy, False), [(repo, "v1.0.0", "b"*40), (repo, "main", "b"*40)])
            for broken in ({}, {"app-prod": fleet["app-prod"]}):
                with self.assertRaises(ValueError):
                    verify(broken, policy, False)
            for key, bad in [("sha", "c"*40), ("ref", "main"), ("image", "registry/app:latest"),
                             ("repository", "example/other"), ("environment", "staging")]:
                changed = copy.deepcopy(fleet)
                changed["app-prod"][key] = bad
                with self.assertRaises(ValueError):
                    verify(changed, policy, False)


unittest.main(argv=["recovery"])
PY
