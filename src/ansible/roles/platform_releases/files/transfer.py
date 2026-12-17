"""One window only. Retain every original PV and every original Helm receipt."""

import json
import os
import subprocess
import sys
from pathlib import Path


def kube(*args, body=None):
    process = subprocess.run(
        ["kubectl", *args],
        input=json.dumps(body) if body is not None else "",
        check=False,
        capture_output=True,
        text=True,
        timeout=210,
    )
    if process.returncode:
        raise SystemExit("kubectl failed: " + " ".join(args[:3]))
    return process.stdout.strip()


def get(*args):
    return json.loads(kube("get", *args, "-o", "json"))


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def fingerprint(path):
    if node.startswith("k3d-proof-"):
        return subprocess.check_output(
            ["docker", "exec", node, "stat", "-c", "%d:%i", path], text=True
        ).strip()
    root = Path(path)
    require(root.is_dir() and not root.is_symlink(), path)
    info = root.stat()
    return info.st_dev, info.st_ino, sum(len(files) for _, _, files in os.walk(root))


def transfer(name, source, target, path):
    pv = get("pv", name)
    spec = pv["spec"]
    ref = spec["claimRef"]
    require(
        spec["persistentVolumeReclaimPolicy"] == "Retain"
        and spec["hostPath"] == {"path": path, "type": "Directory"}
        and ref["name"] == name
        and ref["namespace"] in (source, target),
        name,
    )
    if ref["namespace"] == target:
        return
    before = fingerprint(path)
    if pv["status"]["phase"] == "Bound":
        claim = get("pvc", name, "-n", source)
        require(
            claim["metadata"]["uid"] == ref["uid"]
            and claim["spec"]["volumeName"] == name,
            name,
        )
        kube("delete", "pvc", name, "-n", source, "--timeout=120s")
    kube("wait", "pv", name, "--for=jsonpath={.status.phase}=Released", "--timeout=60s")
    patch = [
        {"op": "test", "path": "/metadata/uid", "value": pv["metadata"]["uid"]},
        {"op": "test", "path": "/spec/claimRef", "value": ref},
        {
            "op": "test",
            "path": "/spec/persistentVolumeReclaimPolicy",
            "value": "Retain",
        },
        {
            "op": "replace",
            "path": "/spec/claimRef",
            "value": {"name": name, "namespace": target},
        },
        {
            "op": "replace",
            "path": "/metadata/annotations/meta.helm.sh~1release-namespace",
            "value": target,
        },
    ]
    kube("patch", "pv", name, "--type=json", "-p", json.dumps(patch))
    require(before == fingerprint(path), name)
    print(name, before, flush=True)


def stop(source):
    for kind in ("deployment", "statefulset"):
        if get(kind, "-n", source)["items"]:
            kube("scale", kind, "--all", "--replicas=0", "-n", source)
    for ds in get("daemonsets", "-n", source)["items"]:
        kube(
            "patch",
            "daemonset",
            ds["metadata"]["name"],
            "-n",
            source,
            "-p",
            '{"spec":{"template":{"spec":{"nodeSelector":{"studio.jterrazz.com/retired":"true"}}}}}',
        )
    if get("pods", "-n", source)["items"]:
        kube("wait", "pod", "--all", "--for=delete", "--timeout=180s", "-n", source)
    require(not get("pods", "-n", source)["items"], source)


def adopt():
    resources = "clusterroles,clusterrolebindings,crd,mutatingwebhookconfigurations,validatingwebhookconfigurations"
    for obj in get(resources)["items"]:
        meta = obj["metadata"]
        annotations = meta.get("annotations", {})
        source = annotations.get(owner)
        if source not in old:
            continue
        release = annotations["meta.helm.sh/release-name"].removesuffix("-manifest")
        require(source == units[release][0], meta["name"])
        kube(
            "annotate",
            obj["kind"],
            meta["name"],
            "--overwrite",
            f"--resource-version={meta['resourceVersion']}",
            owner + "=" + units[release][1],
        )


def prepare():
    for source in sorted(old):
        kube(
            "apply",
            "-f",
            "-",
            body={
                "apiVersion": "networking.k8s.io/v1",
                "kind": "NetworkPolicy",
                "metadata": {"name": "retain-isolation", "namespace": source},
                "spec": {"podSelector": {}, "policyTypes": ["Ingress", "Egress"]},
            },
        )
    for obj in json.loads(os.environ["MIDDLEWARES"]):
        obj["metadata"]["labels"]["app.kubernetes.io/managed-by"] = "Helm"
        obj["metadata"]["annotations"] = {
            owner: "kube-system",
            "meta.helm.sh/release-name": "cluster",
        }
        if not kube(
            "get",
            "middleware",
            obj["metadata"]["name"],
            "-n",
            "kube-system",
            "--ignore-not-found",
            "-o",
            "name",
        ):
            kube("create", "-f", "-", body=obj)


def move():
    for source in sorted(old):
        stop(source)
    for name, (source, target, path) in volumes.items():
        transfer(name, source, target, path)
    adopt()
    for source in sorted(old):
        for label in ("grafana_dashboard=1", "grafana_alert=1"):
            kube("delete", "configmaps", "-l", label, "-n", source)
        kube("delete", "records.studio.jterrazz.com", "--all", "-n", source)
        kube("delete", "ingressroutes.traefik.io", "--all", "-n", source)
    for kind in ("rolebinding", "role"):
        for obj in get(kind, "-n", "kube-system")["items"]:
            meta = obj["metadata"]
            annotations = meta.get("annotations", {})
            if (
                annotations.get(owner) in old
                and annotations.get("meta.helm.sh/release-name") == "cert-manager"
                and meta["name"].endswith(":leaderelection")
            ):
                kube("delete", kind, meta["name"], "-n", "kube-system")


owner = "meta.helm.sh/release-namespace"
node = os.environ["NODE_NAME"]
units = {}
volumes = {}
for record in json.loads(os.environ["CATALOG"]):
    unit, data = record["metadata"]["name"], record["spec"]
    if data["namespace"] == "kube-system":
        continue
    source = "services-" + data["capability"]
    target = data["namespace"]
    units[unit] = (source, target)
    for volume, path in zip(data["volumes"], data["volumePaths"], strict=True):
        volumes[unit + "-" + volume] = (source, target, path)
old = {source for source, _ in units.values()}
live = {item["metadata"]["name"] for item in get("namespaces")["items"]}
if not live.intersection(old):
    sys.exit(0)
require(
    old <= live and len(units) == 20 and len(volumes) == 15, "incomplete migration set"
)
require(get("nodes")["items"][0]["metadata"]["name"] == node, "wrong node")
if sys.argv[1] == "prepare":
    prepare()
elif sys.argv[1] == "move":
    move()
else:
    raise SystemExit("unknown phase")
print("transferred", sys.argv[1])
