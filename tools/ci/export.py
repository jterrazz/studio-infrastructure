"""One launchd run on the agents' Mac. Only numbers and repository names leave it."""

import datetime as dt
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path.home() / ".config/studio-ci-runner"


def usage(items, public):
    actions = [
        item
        for item in items
        if item["product"].lower() == "actions"
        and item["unitType"].lower() == "minutes"
    ]
    # outside: GitHub includes free public jobs in the gross amount.
    gross = sum(
        row["grossAmount"]
        for row in actions
        if row.get("repositoryName", "").split("/")[-1].casefold() not in public
    )
    return {
        "available": 1,
        "usage_minutes": sum(row["quantity"] for row in actions),
        "linux_minutes": round(gross / 0.006, 3),
    }


def billing(app):
    now = dt.datetime.now(dt.UTC)
    try:
        return usage(app.billing(now.year, now.month), app.public_repositories)
    except (FileNotFoundError, PermissionError):
        return {"available": 0}
    except RuntimeError as error:
        if getattr(error, "status", None) in (401, 403, 404):
            return {"available": 0}
    except (OSError, ValueError, TypeError, KeyError):
        pass
    return {"available": 2}


def status(runners, ready):
    guests = [r for r in runners if r["name"].startswith("studio-vm-")]
    online = [r for r in guests if r["status"] == "online"]
    if any(r["busy"] for r in online):
        return 2
    return int(ready and (not guests or bool(online)))


def jobs(lines):
    last = {}
    for line in lines:
        fields = line.split()
        if len(fields) >= 4 and fields[3] in ("busy", "finished"):
            last[fields[1]] = int(dt.datetime.fromisoformat(fields[0]).timestamp())
    return last


def snapshot(service):
    alive = subprocess.run(
        ["launchctl", "list", "com.jterrazz.studio-ci-runner"],
        stdout=subprocess.PIPE,
        check=False,
    ).stdout
    ready = b'"PID" =' in alive
    with (ROOT / "events.log").open() as stream:
        last = jobs(stream)
    repositories = {}
    for repo in service.repositories():
        try:
            guests = service.api(repo, "/actions/runners?per_page=100")["runners"]
            state = status(guests, ready and (ROOT / repo).is_file())
        except (RuntimeError, ValueError, KeyError, OSError, subprocess.TimeoutExpired):
            state = -1
        repositories[repo] = [state, last.get(repo, 0)]
    plan = ROOT / "included-minutes"
    return {
        "repositories": repositories,
        "included": int(plan.read_text()) if plan.exists() else 2000,
        **billing(service.app),
    }


if __name__ == "__main__":
    sys.path.insert(0, str(ROOT / "vm"))
    import service

    payload = json.dumps(snapshot(service)).encode()
    subprocess.run(
        [
            "/usr/bin/ssh",
            "-F",
            "/dev/null",
            "-oBatchMode=yes",
            "-oIdentitiesOnly=yes",
            "-oStrictHostKeyChecking=yes",
            f"-oUserKnownHostsFile={ROOT}/metrics-hosts",
            "-i",
            str(ROOT / "metrics"),
            "studio-ci-metrics@studio-infrastructure.tail77a797.ts.net",
        ],
        input=payload,
        timeout=20,
        check=True,
    )
