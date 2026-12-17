"""Summarize Main from job metadata alone. Neither logs nor arbitrary job names are rendered."""

import json
import os
import sys
from datetime import datetime

CHECKS = ("Plan", "Scripts", "Docs", "Specs", "Ansible", "Kubernetes", "Secrets")
GATES = [
    *[(name, f"check / {name}", "make check") for name in CHECKS],
    ("Rehearse", "check / Upgrade test", "make rehearse"),
    ("Images", "deploy / Images / Plan", "make check"),
    ("Deploy", "deploy / Deploy · platform", "make diff-live"),
    ("Publish", "deploy / Publish · manifest", "make check-chart"),
    ("Tailnet", "deploy / Verify / Smoke · tailnet", "make verify VANTAGE=tailnet"),
    ("Internet", "deploy / Verify / Smoke · internet", "make verify VANTAGE=internet"),
]


def summarize(rows, env):
    jobs = {}
    for job in rows:
        prior = jobs.get(job["name"])
        if prior is None or prior["run_attempt"] < job["run_attempt"]:
            jobs[job["name"]] = job
    needed = env.get("PLATFORM") == "true"
    valid = (
        env.get("CHECK") == "success"
        and env.get("PLATFORM") in ("true", "false")
        and env.get("DEPLOY") == ("success" if needed else "skipped")
    )
    blocked = False
    applied = False
    lines = []
    for label, name, command in GATES:
        job = jobs.get(name)
        duration = "—"
        if job and job["completed_at"] and job["started_at"]:
            duration = (
                str(
                    round(
                        (
                            datetime.fromisoformat(job["completed_at"])
                            - datetime.fromisoformat(job["started_at"])
                        ).total_seconds()
                    )
                )
                + "s"
            )
        status = (job or {}).get("conclusion")
        if not needed and label not in CHECKS and env.get("PLATFORM") == "false":
            result = "skipped (no platform change)"
        elif status == "success":
            result = "passed"
            applied |= label == "Deploy"
        else:
            result = (
                "blocked"
                if blocked and status in ("skipped", None)
                else "missing evidence"
            )
            if status in ("failure", "timed_out", "cancelled"):
                result = "cancelled" if status == "cancelled" else "failed"
            blocked = True
            valid = False
        lines.append(f"| {label} | {result} | {duration} | `{command}` |")
    print(
        "## Platform", "passed" if valid else "incomplete", "·", env["GITHUB_SHA"][:8]
    )
    print("\n| Gate | Result | Duration | Local check |\n| --- | --- | --- | --- |")
    print(*lines, sep="\n")
    if applied and not valid:
        print(
            "\nDeploy finished. Verify the live state before retrying. No automatic rollback ran."
        )
    if not valid:
        print(
            "::error file=.github/workflows/main.yaml,line=1::Missing or failed platform gate. See the run summary for the local check."
        )
    return valid


if __name__ == "__main__":
    sys.exit(0 if summarize(json.load(sys.stdin), os.environ) else 1)
