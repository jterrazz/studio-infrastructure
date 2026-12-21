"""Compare complete renders privately and show storage changes before object changes."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter, defaultdict
from pathlib import Path

# value: at 0.8, two unrelated collectors of the real render read as one rename.
ALIKE = 0.85
# hazard: deleting one of these takes other objects or data with it.
NEVER_PAIRED = {"CustomResourceDefinition", "Namespace", "StatefulSet"}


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


def neutral(value, names):
    """Mask the names an object is known by, so that a rename leaves no trace."""
    if isinstance(value, dict):
        return {neutral(k, names): neutral(v, names) for k, v in value.items()}
    if isinstance(value, list):
        return [neutral(v, names) for v in value]
    if isinstance(value, str):
        for mark, name in enumerate(names):
            if name:
                value = re.sub(rf"(?<!\w){re.escape(name)}(?!\w)", chr(mark), value)
    return value


def fields(obj, own=False):
    """Split an object into its top fields, one level deeper for metadata and spec."""
    meta = obj["metadata"]
    unit = (meta.get("labels") or {}).get("app.kubernetes.io/part-of")
    names = (meta.get("namespace"), meta["name"], unit)
    result = {}
    for top, value in obj.items():
        if top in ("metadata", "spec") and isinstance(value, dict):
            result |= {f"{top}.{k}": v for k, v in value.items()}
        else:
            result[top] = value
    for identity in ("metadata.name", "metadata.namespace"):
        result.pop(identity, None)
    return result if own else {k: neutral(v, names) for k, v in result.items()}


def leaves(value, path=()):
    if isinstance(value, dict) and value:
        for key, child in value.items():
            yield from leaves(child, (*path, key))
    elif isinstance(value, list) and value:
        for child in value:
            yield from leaves(child, (*path, None))
    else:
        yield path, json.dumps(value)


def alike(a, b):
    total = a.total() + b.total()
    return bool(total) and 2 * (a & b).total() / total >= ALIKE


def data_path(key, objects):
    """Name the directory behind a volume or a claim, None when it is unknown."""
    if objects[key]["kind"] == "PersistentVolumeClaim":
        key = f"volumes {objects[key]['spec'].get('volumeName')}"
    return objects[key]["spec"]["hostPath"]["path"] if key in objects else None


def renames(old, new):
    """Pair a removed and an added object when each is the other's only match.

    They match when they are alike as a whole and on the fields that no other
    object of their kind has: shared boilerplate is no evidence of a rename.
    A volume or a claim matches only on the directory that holds its data.
    """
    removed, added = old.keys() - new.keys(), new.keys() - old.keys()
    kinds = {old[k]["kind"] for k in removed} & {new[k]["kind"] for k in added}
    kinds -= NEVER_PAIRED
    bodies, owners = {}, defaultdict(set)
    for side in (old, new):
        for key, obj in side.items():
            if obj["kind"] in kinds:
                body = Counter(leaves(fields(obj)))
                if key in removed or key in added:
                    bodies[key] = body
                for leaf in body:
                    owners[obj["kind"], leaf].add(key)
    matches = []
    for before in removed & bodies.keys():
        for after in added & bodies.keys():
            kind = old[before]["kind"]
            if kind != new[after]["kind"]:
                continue
            if kind in ("PersistentVolume", "PersistentVolumeClaim"):
                path = data_path(before, old)
                if path is not None and path == data_path(after, new):
                    matches.append((before, after))
                continue
            pair = {before, after}
            distinctive = [
                Counter({k: n for k, n in bodies[p].items() if owners[kind, k] <= pair})
                for p in (before, after)
            ]
            if alike(bodies[before], bodies[after]) and alike(*distinctive):
                matches.append((before, after))
    uses = Counter(key for match in matches for key in match)
    return {a: b for a, b in matches if uses[a] == uses[b] == 1}


def print_rename(before, after, old, new):
    print(">", before, "->", after.split(" ", 1)[1], "(renamed)")
    if before.startswith("volumes "):
        print("    was", describe(before, old))
        print("    now", describe(after, new))
    raw = fields(old[before], own=True), fields(new[after], own=True)
    bare = fields(old[before]), fields(new[after])
    # hazard: values stay private, only the names of fields are printed.
    touched = [k for k in sorted(raw[0] | raw[1]) if raw[0].get(k) != raw[1].get(k)]
    differs = [k for k in touched if bare[0].get(k) != bare[1].get(k)]
    follows = [k for k in touched if k not in differs]
    if follows:
        print("    follows the name:", ", ".join(follows))
    if differs:
        print("    differs:", ", ".join(differs))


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
    renamed = renames(old, new)
    for key in keys:
        if key in renamed:
            changed = True
            print_rename(key, renamed[key], old, new)
        if key in renamed or key in renamed.values():
            continue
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
