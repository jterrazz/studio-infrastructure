"""Account for the latest attempt of each required job without rendering external text."""

import json
import os
import sys

CHECKS = (
    "Plan",
    "Scripts",
    "Docs",
    "Specs",
    "Ansible",
    "Kubernetes",
    "Secrets",
    "Platform checks",
)
DEPLOY = "deploy / Deploy · platform"
GATES = (
    "check / Upgrade test",
    "deploy / Images / Plan",
    DEPLOY,
    "deploy / Publish · manifest",
    "deploy / Verify / Smoke · tailnet",
    "deploy / Verify / Smoke · internet",
)


def summarize(rows, env):
    jobs = {
        row["name"]: row["conclusion"]
        for row in sorted(rows, key=lambda row: row["run_attempt"])
    }
    needed = env.get("PLATFORM") == "true"
    valid = (
        env.get("CHECK") == "success"
        and env.get("PLATFORM") in ("true", "false")
        and env.get("DEPLOY") == ("success" if needed else "skipped")
    )
    for name in [*(f"check / {name}" for name in CHECKS), *(GATES if needed else ())]:
        if jobs.get(name) != "success":
            print(f"- {name} failed or missing evidence")
            valid = False
    if not valid and jobs.get(DEPLOY) == "success":
        print(
            "Deploy finished. Verify the live state before retrying. No automatic rollback ran."
        )
    print("Platform passed" if valid else "Platform incomplete")
    return valid


if __name__ == "__main__":
    sys.exit(0 if summarize(json.load(sys.stdin), os.environ) else 1)
