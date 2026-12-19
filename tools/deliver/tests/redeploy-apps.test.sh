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
        with patch.dict(verify.__globals__, api=lambda *_: {"sha": "b"*40}, newest_tag=lambda repo:"v1.0.0", resolve=lambda *_: {}):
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


    def test_partial_rerun(self):
        import io
        import json
        import zipfile
        resolve = verify.__globals__["resolve"]
        sha, tag, digest = "b"*40, "sha-bbbbbbb", "sha256:" + "a"*64
        jobs = [
            dict(id=9, run_attempt=1, name="Deploy / Plan", started_at="00", completed_at="01"),
            dict(id=1, run_attempt=1, name="Build · "+tag, started_at="01", completed_at="02"),
            dict(id=2, run_attempt=1, name="Deploy · prod", started_at="03", completed_at="04"),
            dict(id=3, run_attempt=2, name="Deploy · prod", started_at="05", completed_at="06"),
        ]
        artifacts = [
            dict(id=10, name="plan", created_at="00"),
            dict(id=11, name="build-bbbbbbb", created_at="02"),
            dict(id=12, name="deploy-prod", created_at="04"),
            dict(id=13, name="deploy-prod", created_at="06"),
        ]
        push = dict(env="prod", sha=sha, tag=tag, ref=sha, alias="latest")
        release = dict(push, ref="refs/tags/v1.0.0", alias="v1.0.0")
        reports = {
            "10": dict(image="app", sha=sha, deployments=[push]),
            "11": dict(tag=tag, sha=sha, digest=digest, image=image),
            "13": dict(env="prod", namespace="app-prod", outcome="success", tag=tag, digest=digest),
        }
        def read(*args):
            data = io.BytesIO()
            with zipfile.ZipFile(data, "w") as archive:
                archive.writestr("report.json", json.dumps(reports[args[-1].split("/")[-2]]))
            return data.getvalue()

        def api(repo, path):
            if path.startswith("commits/"):
                return {"sha":sha}
            if path.startswith("deployments?"):
                return [dict(id=4, ref="main", sha=sha)]
            if path.endswith("statuses"):
                return [dict(state="success", log_url=f"https://github.com/{repo}/actions/runs/42/job/3")]
            if "/jobs?" in path:
                return dict(total_count=len(jobs), jobs=[dict(j, conclusion="success") for j in jobs])
            if "/artifacts?" in path:
                return dict(total_count=len(artifacts), artifacts=[dict(a, expired=False, size_in_bytes=100) for a in artifacts])
            return dict(conclusion="success", head_sha=sha)

        args = repo, "prod", "app-prod", image+"@"+digest
        with patch.dict(verify.__globals__, api=api, read=read):
            plan = resolve(*args)
            self.assertEqual((plan["deploy"]["artifact"], plan["build"]["artifact"]), (13, 11))
            artifacts.append(dict(artifacts[-1], id=14))
            with self.assertRaises(ValueError):
                resolve(*args)
            artifacts.pop()
            jobs.append(dict(jobs[1], id=4, run_attempt=2, started_at="03", completed_at="04"))
            artifacts.append(dict(artifacts[1], id=15, created_at="04"))
            reports["15"] = reports["11"]
            plan = resolve(*args)
            self.assertEqual(plan["build"]["artifact"], 15)
            self.assertEqual(plan["plan"]["attempt"], 1)
            for rows in ([], [push, push], [dict(push, tag="wrong")], [dict(push, sha="a"*40)], [dict(release, alias="wrong")]):
                reports["10"]["deployments"] = rows
                with self.assertRaises(ValueError):
                    resolve(*args)
            reports["10"]["deployments"] = [dict(push, env="staging"), release]
            release_policy = {"app-prod": (repo, "prod", "release", image)}
            rows = {"app-prod": dict(repository=repo, environment="prod", image=args[-1])}
            with patch.dict(verify.__globals__, newest_tag=lambda repo:"v1.0.0"):
                self.assertEqual(verify(rows, release_policy, True), [(repo, "v1.0.0", sha)])
                self.assertEqual(verify(rows, release_policy, False), [(repo, "v1.0.0", sha)])
            with patch.dict(verify.__globals__, newest_tag=lambda repo:"v1.0.1"), self.assertRaises(ValueError):
                verify(rows, release_policy, False)
            reports["10"]["deployments"] = [push]
            artifacts.pop(0)
            with self.assertRaises(ValueError):
                resolve(*args)
            artifacts.clear()
            with self.assertRaises(ValueError):
                resolve(*args)
            self.assertEqual(resolve(*args, plan), plan)
            self.replay_without_artifacts(plan, args)
            plan["deploy"]["report"]["digest"] = "wrong"
            with self.assertRaises(ValueError):
                resolve(*args, plan)


    def replay_without_artifacts(self, plan, args):
        import json
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from unittest.mock import Mock

        repo, env, ns, deployed = args
        row = dict(plan, repository=repo, environment=env, image=deployed)
        policy = {ns:(repo, env, "push", image)}
        dispatch = Mock()
        with TemporaryDirectory() as work, patch.dict(verify.__globals__, expected=lambda:policy, read=dispatch):
            saved = Path(work)/"fleet.json"
            saved.write_text(json.dumps({ns:row}))
            with patch.object(sys, "argv", ["recovery", "--from", str(saved)]) as argv:
                main = verify.__globals__["main"]
                main()
                dispatch.assert_not_called()
                argv.append("--apply")
                main()
                dispatch.assert_called_once_with("gh", "workflow", "run", "deploy.yaml", "--repo", repo, "--ref", "main")
                for bad in [dict(row,run="41"), dict(row,build=dict(row["build"],attempt=1)),
                            dict(row,deploy=dict(row["deploy"],artifact=None))]:
                    saved.write_text(json.dumps({ns:bad}))
                    with self.assertRaises(ValueError):
                        main()
                dispatch.assert_called_once()


unittest.main(argv=["recovery"])
PY
