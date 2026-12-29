"""One explicit first install on the Mac. Never run as a reconciler or from application CI."""

import json
import os
import subprocess
from contextlib import ExitStack
from pathlib import Path

TREE = Path(__file__).resolve().parents[2] / "src/kubernetes"
CHART = TREE / "charts/manifest"


def yaml(path):
    return json.loads(subprocess.check_output(["yq", "-o=json", ".", path]))


def plan(app, env, manifest, names):
    if app not in yaml(TREE / "policy/applications.yaml")["applications"]:
        raise ValueError("Unknown application")
    if env not in yaml(TREE / "policy/cluster.yaml")["environments"]:
        raise ValueError("Unknown environment")
    namespace = names["namespace"] % (app, env)
    # invariant: ask the chart to resolve environment overlays and path: . before any release exists.
    rendered = subprocess.check_output(
        [
            "helm",
            "template",
            app,
            CHART,
            "--namespace",
            namespace,
            "-f",
            Path(manifest).resolve(strict=True),
            "--set",
            "context.emit=catalog",
            "--set",
            f"context.environment={env}",
            "--set",
            "context.image=unused",
        ]
    )
    record = json.loads(
        subprocess.check_output(["yq", "-o=json", ".", "-"], input=rendered)
    )
    spec = record["spec"]
    if (
        record["kind"],
        record["metadata"]["name"],
        spec["kind"],
        spec["namespace"],
        spec["environment"],
    ) != ("Record", app, "Application", namespace, env):
        raise ValueError("Record does not match APP and ENVIRONMENT")
    root = Path(names["volumes"] % (app, env))
    paths = [Path(p).relative_to(root) for p in spec["volumePaths"]]
    if not paths or len(paths) != len(spec["volumes"]):
        raise ValueError("Expected one directory per volume")
    # hazard: the Mac share may be case insensitive even when the VM is not.
    for i, path in enumerate(paths):
        if not path.parts or ".." in str(path):
            raise ValueError(f"Unsafe path: {path}")
        for other in paths[:i]:
            a, b = sorted([str(path).lower() + "/", str(other).lower() + "/"])
            if b.startswith(a):
                raise ValueError(f"Overlapping volumes: {path} and {other}")
    return namespace, root, paths


def prepare(share, relative, paths, installed):
    # hazard: never follow a link planted by a workload, or chmod an existing directory.
    with ExitStack() as stack:

        def directory(name, parent=None):
            fd = os.open(name, os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
            stack.callback(os.close, fd)
            return fd

        def create(name, parent):
            try:
                os.mkdir(name, mode=0o700, dir_fd=parent)
                return True
            except FileExistsError:
                return False

        parent = directory(share)
        for part in relative.parts:
            fresh = not installed and create(part, parent)
            parent = directory(part, parent)

        # invariant: only the process that created the environment may initialise its volumes.
        for path in paths:
            fd = parent
            for part in path.parts:
                if fresh:
                    create(part, fd)
                fd = directory(part, fd)
            print("Created" if fresh else "Verified", relative / path)


def main():
    if not all(os.getenv(key) for key in ("APP", "ENVIRONMENT", "MANIFEST")):
        raise ValueError("Supply APP, ENVIRONMENT and MANIFEST")
    names = yaml(CHART / "files/names.yaml")
    namespace, root, paths = plan(
        os.environ["APP"],
        os.environ["ENVIRONMENT"],
        os.environ["MANIFEST"],
        names["application"],
    )
    orb = ["orb", "-m", names["cluster"]["node"], "-u", "root"]
    # invariant: roles/node_base links the VM to this Mac user's volume tree. The user owns the bytes.
    mount = Path("/srv/studio/volumes")
    share = Path.home() / ".local/share/studio-infrastructure/volumes"
    target = subprocess.check_output([*orb, "readlink", mount], text=True).strip()
    if target != "/mnt/mac" + str(share):
        raise ValueError("Wrong Mac share")

    def get(resource):
        return json.loads(
            subprocess.check_output([*orb, "kubectl", "get", resource, "-o", "json"])
        )["items"]

    installed = any(ns["metadata"]["name"] == namespace for ns in get("namespaces"))
    for pv in get("pv"):
        spec = pv["spec"]
        path = Path(spec.get("hostPath", {}).get("path", ""))
        if (
            spec.get("claimRef", {}).get("namespace") == namespace
            or path == root
            or root in path.parents
        ):
            installed = True
    prepare(share, root.relative_to(mount), paths, installed)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(
            f"{error}. Stop and inspect the share and backups before deploying."
        )
