"""Save and replay a verified release plan for a repave."""

import argparse
import io
import json
import os
import re
import shlex
import subprocess
import sys
import time
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "src/kubernetes"


def read(*command):
    return subprocess.check_output(command, timeout=60)


def yaml(path):
    return json.loads(read("yq", "-o=json", ".", ROOT / path))


def api(repo, path):
    return json.loads(read("gh", "api", f"repos/{repo}/{path}"))


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def expected():
    names = yaml("charts/manifest/files/names.yaml")
    apps = yaml("policy/applications.yaml")["applications"]
    return {
        names["application"]["namespace"] % (app, env): (
            f"{names['github']['owner']}/{app}",
            env,
            event,
            f"{names['registry']['host']}/{app}",
        )
        for app, config in apps.items()
        for env, event in config["instances"].items()
    }


def discover():
    cmd = shlex.split(os.environ.get("CLUSTER_KUBECTL") or "kubectl")
    records = json.loads(read(*cmd, "get", "records", "-A", "-o", "json"))
    inventory = {}
    for record in records["items"]:
        spec = record["spec"]
        if spec["kind"] != "Application":
            continue
        ns = record["metadata"]["namespace"]
        require(ns == spec["namespace"] and ns not in inventory, "ambiguous Record")
        images = {item["image"] for item in spec["workloads"]}
        require(len(images) == 1, f"{ns} needs one deployed image")
        inventory[ns] = {
            "repository": spec["repository"],
            "environment": spec["environment"],
            "image": images.pop(),
        }
    return inventory


def receipt(repo, run, name):
    artifacts = api(repo, f"actions/runs/{run}/artifacts")["artifacts"]
    matches = [a for a in artifacts if a["name"] == name and not a["expired"]]
    require(
        len(matches) == 1 and matches[0]["size_in_bytes"] < 100000,
        "missing or ambiguous receipt",
    )
    data = read("gh", "api", f"repos/{repo}/actions/artifacts/{matches[0]['id']}/zip")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        files = archive.infolist()
        require(len(files) == 1 and files[0].file_size < 100000, "invalid receipt")
        return json.loads(archive.read(files[0]))


def resolve(repo, env, ns, image):
    latest = api(repo, f"deployments?environment={env}&per_page=1")[0]
    status = api(repo, f"deployments/{latest['id']}/statuses")[0]
    require(status["state"] == "success", f"{ns} has no successful current deployment")
    match = re.fullmatch(
        rf"https://github.com/{re.escape(repo)}/actions/runs/(\d+)/job/\d+",
        status["log_url"],
    )
    require(match, f"{ns} has no delivery run")
    run = match[1]
    require(
        api(repo, f"actions/runs/{run}")["conclusion"] == "success",
        f"{ns} failed verification",
    )
    deploy = receipt(repo, run, f"deploy-{env}")
    require(
        deploy["namespace"] == ns
        and deploy["env"] == env
        and deploy["outcome"] == "success"
        and image.endswith("@" + deploy["digest"]),
        f"{ns} differs from its receipt",
    )
    build = receipt(repo, run, "build-" + deploy["tag"].removeprefix("sha-"))
    require(build["image"] + "@" + build["digest"] == image, f"{ns} differs from Build")
    ref = latest["ref"]
    if ref == "main" and latest["sha"] != build["sha"]:
        tags = api(repo, "tags?per_page=100")
        versions = [
            tag["name"]
            for tag in tags
            if tag["commit"]["sha"] == build["sha"] and tag["name"].startswith("v")
        ]
        require(len(versions) == 1, f"{ns} has no unique release tag")
        ref = versions[0]
    return {"ref": ref, "sha": build["sha"], "run": run}


def verify(fleet, policy, capture):
    require(
        fleet and fleet.keys() == policy.keys(),
        "missing or unexpected application instance",
    )
    dispatches = []
    for ns, (repo, env, event, image) in policy.items():
        row = fleet[ns]
        require(
            row["repository"] == repo
            and row["environment"] == env
            and re.fullmatch(re.escape(image) + r"@sha256:[0-9a-f]{64}", row["image"]),
            f"{ns} identity mismatch",
        )
        if capture:
            row.update(resolve(repo, env, ns, row["image"]))
        ref, sha = row["ref"], row["sha"]
        require(
            (ref == "main" and event == "push")
            or (event == "release" and re.fullmatch(r"v[0-9]+[.][0-9]+[.][0-9]+", ref)),
            f"{ns} wrong release channel",
        )
        require(
            re.fullmatch(r"[a-f0-9]{40}", sha)
            and api(repo, f"commits/{ref}")["sha"] == sha,
            f"{ns} moved since deployment",
        )
        dispatches.append((repo, ref, sha))
    return list(dict.fromkeys(dispatches))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="file", type=Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    require(not args.apply or args.file, "save and review the plan first")
    fleet = json.loads(args.file.read_text()) if args.file else discover()
    dispatches = verify(fleet, expected(), not args.file)
    if not args.apply:
        print(json.dumps(fleet, indent=2, sort_keys=True))
        return
    for ns, row in fleet.items():
        current = resolve(row["repository"], row["environment"], ns, row["image"])
        require(
            all(row[key] == value for key, value in current.items()),
            f"{ns} receipt changed",
        )
    for index, (repo, ref, sha) in enumerate(dispatches):
        if index:
            time.sleep(20)
        # hazard: an old tag carries its old workflow and trust anchors.
        inputs = [] if ref == "main" else ["-f", f"restore-release={ref}@{sha}"]
        read(
            "gh",
            "workflow",
            "run",
            "deploy.yaml",
            "--repo",
            repo,
            "--ref",
            "main",
            *inputs,
        )
        print(f"Dispatched {repo} at {ref}")


if __name__ == "__main__":
    try:
        main()
    except (
        ValueError,
        KeyError,
        IndexError,
        TypeError,
        subprocess.SubprocessError,
        zipfile.BadZipFile,
    ) as error:
        sys.exit(
            f"Recovery refused: {error if type(error) is ValueError else type(error).__name__}"
        )
