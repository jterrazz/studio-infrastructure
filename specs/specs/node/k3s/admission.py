"""Submit synthetic objects only. Never return the API response or persist a probe."""

import json
import subprocess


def probe(resource, reason=None, identity=()):
    result = subprocess.run(
        ["kubectl", "create", "--dry-run=server", "-f", "-", *identity],
        input=json.dumps(resource),
        check=False,
        text=True,
        capture_output=True,
        timeout=15,
    )
    if reason is None:
        valid = result.returncode == 0 and "server dry run" in result.stdout
    else:
        valid = result.returncode == 1 and reason in result.stderr
    if not valid:
        print(
            resource["kind"],
            resource["metadata"].get("namespace", "cluster"),
            reason or "control",
        )
        raise SystemExit(1)


metadata = {"namespace": "default", "name": "admission-probe"}
service = {
    "apiVersion": "v1",
    "kind": "Service",
    "metadata": metadata,
    "spec": {"ports": [{"port": 3000}]},
}
probe(service)
service["spec"]["externalIPs"] = ["192.0.2.1"]
probe(service, "Use of external IPs is denied by admission control")

record = {
    "apiVersion": "studio.jterrazz.com/v1",
    "kind": "Record",
    "metadata": metadata,
    "spec": {
        "title": "probe",
        "namespace": "default",
        "environment": "prod",
        "kind": "Service",
        "capability": "probe",
        "checks": [],
        "workloads": [],
        "consumes": [],
        "exposes": [],
        "dashboards": [],
        "volumes": [],
    },
}
probe(record)
record["spec"]["namespace"] = "kube-system"
probe(record, "a Record in default states namespace default, not kube-system")

volume = {
    "apiVersion": "v1",
    "kind": "PersistentVolume",
    "metadata": {
        "name": "admission-probe-prod-data",
        "labels": {"studio.jterrazz.com/repository": "admission-probe"},
    },
    "spec": {
        "capacity": {"storage": "1Gi"},
        "accessModes": ["ReadWriteOnce"],
        "claimRef": {"namespace": "admission-probe-prod", "name": "data"},
        "hostPath": {
            "path": "/srv/studio/volumes/applications/admission-probe/prod/data",
            "type": "Directory",
        },
    },
}
identity = [
    "--as=github:jterrazz/admission-probe",
    "--as-group=github-actions:jterrazz",
    "--as-group=system:authenticated",
]
probe(volume, identity=identity)
volume["spec"]["hostPath"]["path"] = "/"
probe(volume, "an app volume is <instance>-<volume>", identity)

pod = {
    "apiVersion": "v1",
    "kind": "Pod",
    "metadata": {"name": "admission-probe", "namespace": "services-agents"},
    "spec": {"containers": [{"name": "probe", "image": "busybox"}]},
}
probe(pod)
pod["spec"]["hostIPC"] = True
probe(pod, "asks for host access, which only node-exporter and node-logs")
