"""Compare complete renders privately and show storage changes before object changes."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path


def run(*args):
    return subprocess.check_output(args, stderr=subprocess.DEVNULL)


def render(tree, out):
    command = ["helmfile", "--file", tree / "src/kubernetes/helmfile.yaml.gotmpl"]
    releases = json.loads(run(*command, "list", "--output", "json"))
    expected = {
        f"{r['namespace']}--{r['name']}": r["namespace"]
        for r in releases
        if r["enabled"] and r["installed"]
    }
    run(
        *command,
        "template",
        "--skip-tests",
        "--output-dir",
        out,
        "--output-dir-template",
        "{{ .OutputDir }}/{{ .Release.Namespace }}--{{ .Release.Name }}",
    )
    if not expected or set(expected) != {d.name for d in out.iterdir() if d.is_dir()}:
        sys.exit("Incomplete set of rendered releases")
    objects = {}
    for folder, namespace in expected.items():
        files = sorted((out / folder).rglob("*.yaml"))
        if not files:
            sys.exit("No files for a release")
        rows = run(
            "yq", "ea", "-o=json", "-I=0", "select(. != null)", *files
        ).splitlines()
        if not rows:
            sys.exit("Empty release")
        for row in rows:
            obj = json.loads(row)
            kind, meta = obj["kind"], obj["metadata"]
            name = meta["name"]
            if kind == "PersistentVolume":
                key = f"volumes {name}"
            else:
                key = f"{kind} {meta.setdefault('namespace', namespace)}/{name}"
            if not name or not kind or key in objects:
                sys.exit("Invalid or duplicate resource")
            objects[key] = obj
    return objects


def describe(key, objects):
    if not key.startswith("volumes "):
        return key
    spec = objects[key]["spec"]
    claim = spec.get("claimRef", {})
    bound = [
        k.split()[1]
        for k, v in objects.items()
        if v["kind"] == "PersistentVolumeClaim"
        and v["spec"].get("volumeName") == key.split()[1]
    ]
    target = (
        "/".join([claim.get("namespace", ""), claim.get("name", "")]) if claim else "-"
    )
    return (
        f"{key} path={spec['hostPath']['path']} claim={','.join(bound) or target or '-'} "
        f"size={spec['capacity']['storage']} policy={spec['persistentVolumeReclaimPolicy']}"
    )


def compare(old, new, keep):
    changed = False
    keys = sorted(
        old.keys() | new.keys(), key=lambda key: (not key.startswith("volumes "), key)
    )
    if keep:
        keep.mkdir(parents=True, exist_ok=True)
        for label, objects in (("old", old), ("new", new)):
            (keep / f"{label}.txt").write_text(
                "".join(describe(k, objects) + "\n" for k in keys if k in objects)
            )
    for key in keys:
        before = describe(key, old) if key in old else None
        after = describe(key, new) if key in new else None
        if before == after and old[key] == new[key]:
            continue
        changed = True
        if before is None:
            print("+", key, "(new)", after[len(key) :])
        elif after is None:
            print("-", key, "(removed)", before[len(key) :])
        elif before != after:
            print("-", before)
            print("+", after)
        else:
            print("~", key)
    print("differences above" if changed else "no difference")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ref", nargs="?", default="origin/main")
    parser.add_argument("--keep", type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    os.environ.setdefault("NODE_NAME", "studio-infrastructure")
    with tempfile.TemporaryDirectory() as work:
        base = Path(work) / "old-tree"
        try:
            run("git", "-C", root, "worktree", "add", "--detach", base, args.ref)
            compare(
                render(base, Path(work) / "old"),
                render(root, Path(work) / "new"),
                args.keep,
            )
        except (
            OSError,
            ValueError,
            TypeError,
            KeyError,
            subprocess.CalledProcessError,
        ):
            sys.exit("Cannot compare incomplete renders")
        finally:
            subprocess.run(
                ["git", "-C", root, "worktree", "remove", "--force", base],
                check=False,
                capture_output=True,
            )
