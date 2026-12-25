"""Refuse a metric check whose own namespace offers VictoriaMetrics nothing to scrape."""

import json
import re
import sys

STORE = "telemetry-victoria-metrics"


def scraped(workload):
    template = workload["spec"]["template"]
    notes = template["metadata"].get("annotations", {})
    if notes.get("prometheus.io/scrape") != "true":
        return None
    port = int(notes["prometheus.io/port"])
    declared = [
        p["containerPort"]
        for c in template["spec"]["containers"]
        for p in c.get("ports", [])
    ]
    # hazard: the scrape keeps a pod only if a container declares the annotated port.
    return port if port in declared else None


def admits(policy, port):
    return any(
        STORE in peer.get("namespaceSelector", {}).get("matchLabels", {}).values()
        and port in [p["port"] for p in rule.get("ports", [])]
        for rule in policy["spec"].get("ingress", [])
        for peer in rule.get("from", [])
    )


def home(obj, namespaces):
    # outside: helm fills a release's namespace at install; the unit's Record states it.
    meta = obj["metadata"]
    labels = meta.get("labels", {})
    unit = labels.get("studio.jterrazz.com/unit") or labels.get(
        "app.kubernetes.io/instance"
    )
    return meta.get("namespace") or namespaces[unit]


def check(objects):
    judged = 0
    namespaces = {
        o["metadata"]["name"]: o["metadata"]["namespace"]
        for o in objects
        if o["kind"] == "Record"
    }
    for record in (o for o in objects if o["kind"] == "Record"):
        ns = record["metadata"]["namespace"]
        for row in record["spec"]["checks"]:
            # invariant: kube_* and up come from elsewhere; a series selected by the unit's own namespace is its own.
            own = re.findall(rf'(\w+)\{{[^}}]*namespace="{ns}"', row.get("query") or "")
            if not [m for m in own if m != "up" and not m.startswith("kube_")]:
                continue
            judged += 1
            local = [o for o in objects if home(o, namespaces) == ns]
            ports = [
                scraped(o)
                for o in local
                if o["kind"] in {"Deployment", "DaemonSet", "StatefulSet"}
            ]
            if not any(
                admits(o, port)
                for port in ports
                if port
                for o in local
                if o["kind"] == "NetworkPolicy"
            ):
                raise ValueError(
                    f"{ns}: check {row['name']} reads a metric VictoriaMetrics does not collect"
                )
    if not judged:
        raise ValueError("no check reads its own unit's metric: the pattern is stale")


if __name__ == "__main__":
    check([json.loads(line) for line in sys.stdin])
