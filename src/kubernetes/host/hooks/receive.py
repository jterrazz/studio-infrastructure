#!/usr/bin/python3
"""Accept a single bounded snapshot from the runner Mac."""

import json
import math
import os
import re
import signal
import sys
import time
from pathlib import Path


def number(value):
    if (
        type(value) not in (int, float)
        or not math.isfinite(value)
        or not 0 <= value <= 1e11
    ):
        raise ValueError()
    return value


def render(snapshot, now):
    rows = [
        f"studio_ci_timestamp_seconds {now}",
        "studio_ci_budget_euros 0",
        f"studio_ci_included_minutes {number(snapshot['included'])}",
        f"studio_ci_billing_available {number(snapshot['available'])}",
    ]
    if snapshot["available"] == 1:
        for key in ("usage_minutes", "linux_minutes"):
            rows.append(f"studio_ci_{key} {number(snapshot[key])}")
    if not snapshot["repositories"]:
        raise ValueError()
    for repo, (state, last) in snapshot["repositories"].items():
        if (
            not re.fullmatch(r"[a-zA-Z0-9._-]{1,100}", repo)
            or type(state) is not int
            or state not in (-1, 0, 1, 2)
        ):
            raise ValueError()
        labels = f'repository="{repo}"'
        rows.append(
            f'studio_ci_last_job_timestamp_seconds{{{labels},state="{state}"}} {number(last)}'
        )
        rows.append(f"studio_ci_runner_online{{{labels}}} {min(state, 1)}")
    return "\n".join(rows) + "\n"


if __name__ == "__main__":
    signal.alarm(10)
    body = render(json.loads(sys.stdin.buffer.read(8192)), int(time.time()))
    path = Path("/var/lib/node-exporter/textfile/ci") / str(os.getpid())
    os.umask(0o022)
    with path.open("x") as stream:
        stream.write(body)
    path.replace(path.with_name("snapshot"))
