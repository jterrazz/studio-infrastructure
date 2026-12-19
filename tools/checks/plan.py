"""Only skip the upgrade when the complete change is outside deployment inputs."""

import os
import re
import subprocess


def platform(base):
    if not base or not re.fullmatch("[0-9a-f]{40}", base):
        return True
    diff = subprocess.run(
        ["git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD"],
        check=False,
        capture_output=True,
    )
    if diff.returncode:
        return True
    for path in diff.stdout.split(b"\0"):
        if re.fullmatch(
            rb"src/kubernetes/(host|services/[\w-]+/[\w-]+)/README\.md", path
        ):
            continue
        if re.match(
            rb"^(Makefile$|tools/|versions\.yaml$|src/ansible/|src/kubernetes/|specs/|\.github/actions/|\.github/workflows/(check|deploy|main|images|watch)\.yaml$)",
            path,
        ):
            return True
    return False


if __name__ == "__main__":
    base = os.getenv("PR_BASE") or os.getenv("PUSH_BEFORE")
    print(
        "platform=true"
        if os.environ["EVENT"] == "workflow_dispatch" or platform(base)
        else "platform=false"
    )
