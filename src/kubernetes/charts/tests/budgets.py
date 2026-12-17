"""Check the cost of a rollout against the rendered namespace budgets."""

import json
import re
import sys
from collections import defaultdict


def quantity(value):
    match = re.fullmatch(r"(\d+)(m|Mi|Gi)?", str(value))
    if not match:
        raise ValueError(f"unsupported resource quantity {value}")
    return int(match[1]) * {"m": 1, None: 1000, "Mi": 1, "Gi": 1024}[match[2]]


def cost(container, field):
    group, resource = field.split(".")
    return quantity(container.get("resources", {}).get(group, {}).get(resource, 0))


def check(objects):
    budgets = {}
    namespaces = {}
    costs = defaultdict(list)
    for obj in objects:
        meta = obj["metadata"]
        if obj["kind"] == "ResourceQuota":
            budgets[meta["namespace"]] = obj["spec"]["hard"]
        elif obj["kind"] == "Record":
            namespaces[meta["name"]] = meta["namespace"]
    if not budgets or not namespaces:
        raise ValueError("missing namespace budgets or Records")
    for obj in objects:
        if obj["kind"] in {"Record", "ResourceQuota"}:
            continue
        meta = obj["metadata"]
        labels = meta["labels"]
        unit = labels.get("studio.jterrazz.com/unit") or labels.get(
            "app.kubernetes.io/instance"
        )
        ns = meta.get("namespace") or namespaces[unit]
        spec = obj["spec"]
        pod = spec["template"]["spec"]
        for field in ("requests.cpu", "requests.memory", "limits.memory", "pods"):
            if field == "pods":
                amount = 1
            else:
                amount = max(
                    sum(cost(c, field) for c in pod["containers"]),
                    *(cost(c, field) for c in pod.get("initContainers", [])),
                    0,
                )
            costs[ns, field].extend([amount] * spec.get("replicas", 1))
    for (ns, field), usage in costs.items():
        limit = budgets[ns][field]
        ceiling = int(limit) if field == "pods" else quantity(limit)
        if sum(usage) + max(usage, default=0) > ceiling:
            raise ValueError(f"{ns} needs more than {limit} {field} during rollout")


if __name__ == "__main__":
    check([json.loads(line) for line in sys.stdin])
