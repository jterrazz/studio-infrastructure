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


def listing(repo, path, key):
    page = api(repo, path)
    require(page["total_count"] == len(page[key]), "incomplete delivery history")
    return page[key]


def receipt(repo, name, artifacts, job, saved=None):
    proof = {"job": job["id"], "attempt": job["run_attempt"]}
    matches = [
        a
        for a in artifacts
        if a["name"] == name
        and job["started_at"] <= a["created_at"] <= job["completed_at"]
    ]
    if saved and (not matches or (len(matches) == 1 and matches[0]["expired"])):
        require(
            type(saved["artifact"]) is int
            and saved["artifact"] > 0
            and all(saved[k] == v for k, v in proof.items())
            and (not matches or matches[0]["id"] == saved["artifact"]),
            "expired receipt changed",
        )
        return saved
    require(
        len(matches) == 1
        and not matches[0]["expired"]
        and matches[0]["size_in_bytes"] < 100000,
        "missing or ambiguous receipt",
    )
    artifact = matches[0]["id"]
    data = read("gh", "api", f"repos/{repo}/actions/artifacts/{artifact}/zip")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        files = archive.infolist()
        require(len(files) == 1 and files[0].file_size < 100000, "invalid receipt")
        return dict(proof, artifact=artifact, report=json.loads(archive.read(files[0])))


def unique_latest(jobs):
    last = max(j["run_attempt"] for j in jobs)
    matches = [j for j in jobs if j["run_attempt"] == last]
    require(len(matches) == 1, "ambiguous job")
    return matches[0]


def newest_tag(repo):
    refs = (
        read(
            "git",
            "ls-remote",
            "--refs",
            "--sort=version:refname",
            f"https://github.com/{repo}.git",
            "refs/tags/v*",
        )
        .decode()
        .splitlines()
    )
    require(refs, "no release tags")
    return refs[-1].split("\t")[1].removeprefix("refs/tags/")


def resolve(repo, env, ns, image, saved=None):
    latest = api(repo, f"deployments?environment={env}&per_page=1")[0]
    status = api(repo, f"deployments/{latest['id']}/statuses")[0]
    require(status["state"] == "success", f"{ns} has no successful current deployment")
    match = re.fullmatch(
        rf"https://github.com/{re.escape(repo)}/actions/runs/(\d+)/job/(\d+)",
        status["log_url"],
    )
    require(match, f"{ns} has no delivery run")
    run, job_id = match.groups()
    delivery = api(repo, f"actions/runs/{run}")
    require(
        delivery["conclusion"] == "success" and delivery["head_sha"] == latest["sha"],
        f"{ns} failed verification",
    )
    jobs = listing(repo, f"actions/runs/{run}/jobs?filter=all&per_page=100", "jobs")
    artifacts = listing(repo, f"actions/runs/{run}/artifacts?per_page=100", "artifacts")
    jobs = [job for job in jobs if job["conclusion"] == "success"]
    deploy_jobs = [
        job
        for job in jobs
        if str(job["id"]) == job_id and job["name"].endswith(f"Deploy · {env}")
    ]
    require(len(deploy_jobs) == 1, f"{ns} missing successful deploy job")
    job = deploy_jobs[0]
    target = receipt(repo, f"deploy-{env}", artifacts, job, saved and saved["deploy"])
    deploy = target["report"]
    require(
        deploy["namespace"] == ns
        and deploy["env"] == env
        and deploy["outcome"] == "success"
        and image.endswith("@" + deploy["digest"]),
        f"{ns} differs from its receipt",
    )
    builds = [
        j
        for j in jobs
        if j["name"].endswith(f"Build · {deploy['tag']}")
        and j["completed_at"] <= job["started_at"]
        and j["run_attempt"] <= job["run_attempt"]
    ]
    require(builds, f"{ns} missing Build")
    build_job = unique_latest(builds)
    source = receipt(
        repo,
        "build-" + deploy["tag"].removeprefix("sha-"),
        artifacts,
        build_job,
        saved and saved["build"],
    )
    build = source["report"]
    require(
        build["tag"] == deploy["tag"] == "sha-" + build["sha"][:7], "wrong build tag"
    )
    require(build["image"] + "@" + build["digest"] == image, f"{ns} differs from Build")
    plans = [
        j
        for j in jobs
        if j["name"].split(" / ")[-1] == "Plan"
        and j["run_attempt"] <= source["attempt"]
        and j["completed_at"] <= build_job["started_at"]
    ]
    require(plans, f"{ns} missing Plan")
    plan = receipt(
        repo, "plan", artifacts, unique_latest(plans), saved and saved["plan"]
    )
    report = plan["report"]
    rows = [r for r in report["deployments"] if r["env"] == env]
    require(
        report["image"] == repo.split("/")[-1]
        and report["sha"] == delivery["head_sha"]
        and len(rows) == 1
        and rows[0]["sha"] == build["sha"]
        and rows[0]["tag"] == build["tag"],
        f"{ns} differs from Plan",
    )
    row = rows[0]
    if row["ref"] == build["sha"]:
        require(
            latest["ref"] == "main"
            and latest["sha"] == build["sha"]
            and row["alias"] == "latest",
            f"{ns} wrong push source",
        )
        ref = "main"
    else:
        ref = row["alias"]
        require(
            row["ref"] == "refs/tags/" + ref and latest["ref"] in ("main", ref),
            f"{ns} wrong release source",
        )
    return {
        "ref": ref,
        "plan": plan,
        "sha": build["sha"],
        "run": run,
        "deploy": target,
        "build": source,
    }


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
        current = resolve(repo, env, ns, row["image"], None if capture else row)
        if capture:
            row.update(current)
        else:
            require(
                all(row[key] == value for key, value in current.items()),
                f"{ns} receipt changed",
            )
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
        if event == "release":
            require(newest_tag(repo) == ref, f"{ns} superseded release")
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
