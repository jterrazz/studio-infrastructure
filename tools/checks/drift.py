"""Fail closed on an incomplete Ansible run. Never replay controller output."""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

HOST = "studio-infrastructure"
FIELDS = ("ok", "changed", "failures", "unreachable", "ignored", "rescued", "skipped")


def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError
    return dict(pairs)


def clean(output, status):
    try:
        recap = json.loads(output, object_pairs_hook=unique)
        if set(recap["stats"]) != {HOST}:
            return False
        counts = recap["stats"][HOST]
        if any(type(counts[k]) is not int or counts[k] < 0 for k in FIELDS):
            return False
        print(" ".join(f"{key}={counts[key]}" for key in FIELDS))
        for path in recap["tasks"]:
            task = path.removeprefix(str(Path.cwd().parent) + "/")
            if re.fullmatch(
                r"(ansible/roles/\w+/(tasks|handlers)|ansible/playbooks|kubernetes/[\w/-]+/hooks)/[\w-]+\.yml:\d+",
                task,
            ):
                print(task)
        return (
            status == 0
            and counts["ok"] > 0
            and not any(counts[k] for k in FIELDS[1:-1])
        )
    except (ValueError, KeyError, TypeError, AttributeError):
        return False


def check(play, inventory):
    print(f"Checking {play}")
    run = subprocess.run(
        ["ansible-playbook", play, "--check", "-i", inventory],
        check=False,
        env=dict(
            os.environ,
            ANSIBLE_STDOUT_CALLBACK="recap",
            ANSIBLE_CALLBACKS_ENABLED="recap",
            ANSIBLE_CALLBACK_PLUGINS=str(Path(__file__).parent / "callbacks"),
            ANSIBLE_NOCOLOR="1",
        ),
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    if not clean(run.stdout, run.returncode):
        print(f"{play} drift or incomplete check (exit {run.returncode})")
        return False
    return True


if __name__ == "__main__":
    results = [
        check(f"playbooks/{play}.yml", sys.argv[1]) for play in ("host", "platform")
    ]
    sys.exit(0 if all(results) else 1)
