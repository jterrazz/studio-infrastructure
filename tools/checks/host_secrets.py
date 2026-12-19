"""Check the host allow-list against the tree and, with a CLI session, prod."""

import json
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "generate"))
from reference import ROOT, names, read, synced_keys, units


def check(allowed, host, owned):
    unexpected = set(host) - allowed
    shared = allowed.intersection(owned)
    if unexpected or shared:
        raise SystemExit(
            f"/host: unlisted {sorted(unexpected)}, unit keys {sorted(shared)}"
        )


def live_keys(api, project, environment, folder):
    def cli(*args):
        return subprocess.run(
            ["infisical", *args, "--domain", api, "--silent", "-o", "json"],
            check=False,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            timeout=30,
        )

    if shutil.which("infisical"):
        projects = cli("secrets-manager", "projects", "list")
        if projects.returncode == 0:
            for item in json.loads(projects.stdout):
                if item["slug"] == project:
                    result = cli(
                        "secrets",
                        "--projectId",
                        item["id"],
                        "--env",
                        environment,
                        "--path",
                        folder,
                        "--expand=false",
                    )
                    if result.returncode:
                        sys.exit("Cannot read the Infisical host folder")
                    keys = {row["secretKey"] for row in json.loads(result.stdout) or []}
                    print(f"Checked {len(keys)} live host keys")
                    return keys
    print("No Infisical project session. Checking declarations only.")
    return set()


def main():
    grammar = names()
    folder = grammar["host"]["secrets"]
    inventory = read(ROOT / "src/ansible/inventories/group_vars/all/deploy-secrets.yml")
    allowed = set(inventory["infisical_host_keys"])
    host, owned = set(), set()
    for entry in inventory["infisical_secrets"]:
        path = entry["path"].rstrip("/")
        if path == folder:
            host.add(entry["key"])
        elif path:
            owned.add(entry["key"])
    for unit in units():
        if unit["kind"] == "Service":
            owned.update(synced_keys(unit))
    check(allowed, host, owned)
    live = live_keys(
        grammar["secrets"]["api"],
        inventory["infisical_project"],
        inventory["infisical_environment"],
        folder,
    )
    check(allowed, live, owned)


if __name__ == "__main__":
    main()
