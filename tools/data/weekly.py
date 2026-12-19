"""Install or run the weekly restore proof on the Mac that owns the exports."""

import calendar
import csv
import json
import os
import plistlib
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LABEL = "com.jterrazz.studio-restore"
NODE = ["orb", "-m", "studio-infrastructure", "sudo"]


def install():
    domain = f"gui/{os.getuid()}"
    plist = Path.home() / "Library/LaunchAgents" / f"{LABEL}.plist"
    plist.parent.mkdir(exist_ok=True)
    plist.write_bytes(
        plistlib.dumps(
            {
                "Label": LABEL,
                "ProgramArguments": [sys.executable, str(Path(__file__).resolve())],
                "EnvironmentVariables": {
                    "PATH": f"{Path.home()}/.orbstack/bin:/opt/homebrew/bin:/usr/bin:/bin"
                },
                "StartCalendarInterval": {"Weekday": 3, "Hour": 8, "Minute": 15},
            }
        )
    )
    subprocess.run(
        ["launchctl", "bootout", f"{domain}/{LABEL}"],
        check=False,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(["launchctl", "bootstrap", domain, str(plist)], check=True)


def validate(night, volumes, now):
    stamp = time.strptime(night.name, "%Y%m%dT%H%M%SZ")
    age = now - calendar.timegm(stamp)
    if not 0 <= age < 86400:
        raise ValueError("No fresh export")
    expected = {}
    for item in volumes:
        meta = item["metadata"]
        skip = meta.get("annotations", {}).get("studio.jterrazz.com/backup") == "none"
        staging = (
            meta.get("labels", {}).get("studio.jterrazz.com/environment") == "staging"
        )
        expected[meta["name"]] = (
            "skip:declared" if skip else "skip:staging" if staging else "ok"
        )
    if inventory(night) != expected:
        raise ValueError("Export differs from live volumes")


def inventory(night, counts=None):
    seen = {}
    sqlite = set()
    files = set()
    with (night / "index.tsv").open() as stream:
        for name, kind, volume, _, image, size, status in csv.reader(
            stream, delimiter="\t"
        ):
            if status == "skipped" and kind.startswith("skip:"):
                outcome = kind
            elif (
                status == "ok"
                and kind in ("postgres", "clickhouse", "sqlite", "files")
                and re.fullmatch(r"[a-zA-Z0-9._-]+[.]age", name)
                and name not in files
                and (night / name).stat().st_size == int(size) > 0
            ):
                files.add(name)
                outcome = "ok"
            else:
                raise ValueError("Incomplete export")
            if kind in ("postgres", "clickhouse") and not re.fullmatch(
                r"(postgres|clickhouse/clickhouse-server):[\w.-]+@sha256:[a-f0-9]{64}",
                image,
            ):
                raise ValueError("Unexpected restore image")
            if kind == "sqlite":
                sqlite.add(volume)
                continue
            if volume in seen:
                raise ValueError("Duplicate volume")
            seen[volume] = kind if status == "ok" else outcome
    if any(seen.get(volume) != "files" for volume in sqlite):
        raise ValueError("SQLite without its file volume")
    archives = {
        p.name for p in night.glob("*.age") if p.is_file() and not p.is_symlink()
    }
    if not files or "counts.tsv.age" in files or archives != files | {"counts.tsv.age"}:
        raise ValueError("Archive set differs from export index")
    if counts is not None:
        tables = set()
        with counts.open() as stream:
            for name, table, count in csv.reader(
                stream, delimiter="\t", quoting=csv.QUOTE_NONE
            ):
                if not table or (name, table) in tables or not count.isdecimal():
                    raise ValueError("Invalid or duplicate count")
                tables.add((name, table))
        if {name for name, _ in tables} != files:
            raise ValueError("Source counts differ from export index")
    return {
        volume: kind if kind.startswith("skip:") else "ok"
        for volume, kind in seen.items()
    }


def run():
    proof = 0
    try:
        exports = Path.home() / ".local/share/studio-infrastructure/exports"
        night = max(exports.glob("*/index.tsv")).parent
        volumes = subprocess.check_output(
            [*NODE, "k3s", "kubectl", "get", "pv", "-o", "json"],
            stdin=subprocess.DEVNULL,
        )
        validate(night, json.loads(volumes)["items"], time.time())
        subprocess.run(
            ["make", "restore-test", f"ARGS=--night {night.name}"], cwd=ROOT, check=True
        )
        proof = int(time.time())
    finally:
        subprocess.run(
            [
                *NODE,
                "bash",
                "-ec",
                """
cd /var/lib/node-exporter/textfile
tmp=$(mktemp .restore.XXXXXX)
cat > "$tmp"
chmod 644 "$tmp"
mv "$tmp" studio_restore.prom
""",
            ],
            input=f"studio_restore_proof_timestamp_seconds {proof}\n".encode(),
            check=True,
        )


if __name__ == "__main__":
    if sys.argv[1:2] == ["--inventory"]:
        inventory(Path(sys.argv[2]), Path(sys.argv[3]))
    elif sys.argv[1:] == ["--install"]:
        install()
    else:
        run()
