"""Install the exporter alongside the runner without restarting the runner."""

import os
import plistlib
import shutil
import subprocess
import sys
from pathlib import Path

os.umask(0o077)
root = Path.home() / ".config/studio-ci-runner"
repo = Path(__file__).resolve().parents[2]
label = "com.jterrazz.studio-ci-metrics"
domain = f"gui/{os.getuid()}"
plist = Path.home() / "Library/LaunchAgents" / f"{label}.plist"
if not (root / "export.py").is_file():
    sys.exit("Install jterrazz/studio-ci first")
shutil.copyfile(repo / "src/ansible/inventories/known_hosts", root / "metrics-hosts")

plist.write_bytes(
    plistlib.dumps(
        {
            "Label": label,
            "ProgramArguments": [sys.executable, "-B", str(root / "export.py")],
            "EnvironmentVariables": {"PATH": "/opt/homebrew/bin:/usr/bin:/bin"},
            "RunAtLoad": True,
            "StartInterval": 60,
        }
    )
)
subprocess.run(
    ["launchctl", "bootout", f"{domain}/{label}"],
    check=False,
    stderr=subprocess.DEVNULL,
)
subprocess.run(["launchctl", "bootstrap", domain, str(plist)], check=True)
