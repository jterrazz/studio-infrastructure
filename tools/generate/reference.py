"""Read the cross-unit views offline. Never resolve a secret value."""

import argparse
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KUBERNETES = ROOT / "src/kubernetes"
CHART = KUBERNETES / "charts/manifest"


def read(path):
    return json.loads(subprocess.check_output(["yq", "-o=json", ".", path]))


def table(header, rows):
    if not rows:
        return "None."
    lines = [
        "| " + " | ".join(header) + " |",
        "| " + " | ".join("---" for _ in header) + " |",
    ]
    lines += [
        "| " + " | ".join(str(cell).replace("|", "\\|") for cell in row) + " |"
        for row in rows
    ]
    return "\n".join(lines)


def plain(text):
    """Escape what GitHub would read as an HTML tag, outside code spans."""
    parts = re.split(r"(`[^`]*`)", text)
    return "".join(
        part if part.startswith("`") else part.replace("<", "\\<") for part in parts
    )


def code(value):
    return f"`{value}`"


def manifests(paths):
    """Use a batch only if every file gave one document in order, without warnings."""
    try:
        # hazard: yq warns about merge keys once per process. Read those files separately.
        files = [path for path in paths if b"<<" not in path.read_bytes()]
        if not files:
            return {}
        result = subprocess.run(
            ["yq", "-N", "-o=json", "-I=0", "[fileIndex, .]", *files],
            capture_output=True,
            check=True,
        )
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        indexes = [index for index, _ in rows]
        if not result.stderr and indexes == list(range(len(files))):
            return {files[index]: value for index, value in rows}
    except (OSError, ValueError, subprocess.CalledProcessError):
        # invariant: read in order again so the first bad file gives its own diagnostic.
        pass
    return {}


def units():
    """Every unit of this tree: the host first, then the services by capability and name."""
    host = KUBERNETES / "host/manifest.yaml"
    paths = [host, *sorted(KUBERNETES.glob("services/*/*/manifest.yaml"))]
    shared = manifests(paths)
    return [
        {
            "capability": None if path == host else path.parents[1].name,
            "dir": path.parent,
            **(shared[path] if path in shared else read(path)),
        }
        for path in paths
    ]


def fill(pattern, arguments):
    return pattern % tuple(arguments[: pattern.count("%s")])


def names():
    return read(CHART / "files/names.yaml")


def secrets_folder(unit, grammar):
    if unit["capability"] is None:
        return grammar["host"]["secrets"]
    return fill(
        grammar["service"]["secrets"], (unit["capability"], unit["identity"]["name"])
    )


def link(unit):
    return (
        f"[{unit['identity']['name']}](../../{unit['dir'].relative_to(ROOT)}/README.md)"
    )


def audience(host, to, grammar):
    if host.endswith(grammar["zones"]["staging"]):
        return "staging (tailnet)"
    if host.endswith(grammar["zones"]["tailnet"]):
        return "tailnet"
    return "internet" if to is None or "internet" in to else "tailnet"


def application_hosts(policy):
    return [
        host
        for listeners in policy.get("routes", {}).values()
        for hosts in listeners.values()
        for host in hosts
    ]


def render_hosts():
    grammar = names()
    rows = []
    for unit in units():
        for entry in unit.get("connections", {}).get("exposes", []):
            host = entry.get("host")
            if not host:
                continue
            serves = f"{unit['identity']['title']}: connection {code(entry['name'])}"
            if host.startswith("*."):
                serves = (
                    f"the zone's wildcard certificate, connection {code(entry['name'])}"
                )
            if entry.get("path"):
                serves += f", path {code(entry['path'])}"
            if entry.get("redirectTo"):
                serves += f", redirects to {code(entry['redirectTo'])}"
            rows.append(
                (code(host), audience(host, entry["to"], grammar), link(unit), serves)
            )
    for name, policy in sorted(
        read(KUBERNETES / "policy/applications.yaml")["applications"].items()
    ):
        for host in application_hosts(policy):
            rows.append(
                (
                    code(host),
                    audience(host, None, grammar),
                    f"[{name}](https://github.com/{grammar['github']['owner']}/{name})",
                    "granted to the application, whose own manifest routes it",
                )
            )
    rows.sort(key=lambda row: (row[1], row[0].strip("`*.")))
    return table(("Host", "Reached from", "Unit", "Serves"), rows)


def short(image):
    return image.split("@")[0].split("/")[-1]


def runs(runtime):
    if "chart" in runtime:
        chart = runtime["chart"]
        return f"upstream chart {code(chart['name'] + ' ' + str(chart['version']))}"
    if "bundled" in runtime:
        return f"bundled with k3s, in {code(runtime['bundled']['namespace'])}"
    if not runtime:
        return "nothing"
    return "<br/>".join(
        f"{code(name)}: {code(short(workload['image']))}"
        for name, workload in runtime.items()
    )


def keeps(storage):
    # invariant: /var/lib is the node's own disk, lost on a repave; /srv outlives the node.
    return (
        "<br/>".join(
            f"{code(volume)} {spec['size']}"
            + (", not exported" if spec.get("backup") == "none" else "")
            + (", node-local" if spec["path"].startswith("/var/lib/") else "")
            for volume, spec in storage.items()
        )
        or "nothing"
    )


def render_services():
    grammar = names()
    sections = []
    capabilities = {}
    for unit in units():
        if unit["capability"] is not None:
            capabilities.setdefault(unit["capability"], []).append(unit)
    for capability, members in capabilities.items():
        rows = []
        for unit in members:
            hosts = sorted(
                {
                    entry["host"]
                    for entry in unit.get("connections", {}).get("exposes", [])
                    if entry.get("host")
                }
            )
            rows.append(
                (
                    link(unit),
                    unit["identity"]["title"],
                    unit["identity"]["description"],
                    runs(unit.get("runtime") or {}),
                    keeps(unit.get("storage") or {}),
                    "<br/>".join(code(host) for host in hosts) or "no host",
                )
            )
        namespace = fill(grammar["service"]["namespace"], (capability, "<service>"))
        sections.append(
            f"## {capability}\n\nNamespace `{namespace}`, secrets under "
            f"`{fill(grammar['service']['secrets'], (capability, '<service>'))}`.\n\n"
            + table(
                ("Unit", "Title", "What it is", "Runs", "Keeps", "Answers at"), rows
            )
        )
    return "\n\n".join(sections)


def template_keys(unit, source):
    return sorted(
        set(
            re.findall(
                r"\.([A-Za-z_][A-Za-z0-9_]*)\.Value", (unit["dir"] / source).read_text()
            )
        )
    )


def synced_keys(unit):
    runtime = unit.get("runtime") or {}
    found = {}

    def add(key, use, found=found):
        found.setdefault(key, []).append(use)

    for name, workload in runtime.items():
        if name == "chart":
            for key in workload.get("secrets", []):
                add(key, "the upstream chart's values, by name")
            for target, source in workload.get("secretTemplates", {}).items():
                for key in template_keys(unit, source):
                    add(key, f"the file {code(target)}, rendered by the operator")
            continue
        if name == "bundled":
            continue
        for key in workload.get("secrets", []):
            add(key, f"env of {code(name)}")
        for path, key in workload.get("secretFiles", {}).items():
            if "/" in key:
                continue
            add(key, f"file {code(path)} in {code(name)}")
    return found


def render_synced_secrets():
    grammar = names()
    rows = []
    for unit in units():
        folder = secrets_folder(unit, grammar)
        found = synced_keys(unit)
        for key in sorted(found):
            rows.append(
                (
                    link(unit),
                    code(folder),
                    code(key),
                    "<br/>".join(dict.fromkeys(found[key])),
                )
            )
    return table(("Unit", "Folder", "Key", "Read as"), rows)


def resolve(node, schema):
    if "$ref" in node:
        merged = dict(schema["definitions"][node["$ref"].split("/")[-1]])
        merged.update({key: value for key, value in node.items() if key != "$ref"})
        return resolve(merged, schema)
    if "allOf" in node and not node.get("properties"):
        merged = {key: value for key, value in node.items() if key != "allOf"}
        for part in node["allOf"]:
            part = resolve(part, schema)
            for key, value in part.items():
                if (
                    key == "additionalProperties"
                    and isinstance(merged.get(key), dict)
                    and isinstance(value, dict)
                ):
                    # A required-only branch may restate a property with an empty schema.
                    properties = {
                        **value.get("properties", {}),
                        **merged[key].get("properties", {}),
                    }
                    merged[key] = {**merged[key], **value}
                    if properties:
                        merged[key]["properties"] = properties
                else:
                    merged.setdefault(key, value)
        return merged
    return node


def kind(node):
    if "const" in node:
        return "constant"
    if "enum" in node:
        return "one of"
    if "anyOf" in node and all("type" in choice for choice in node["anyOf"]):
        return " or ".join(kind(choice) for choice in node["anyOf"])
    kinds = node.get("type") or ("choice" if "oneOf" in node else "any")
    return " or ".join(kinds) if isinstance(kinds, list) else kinds


def allowed(node, required):
    parts = []
    if required:
        parts.append("required")
    if "const" in node:
        parts.append(code(node["const"]))
    if "enum" in node:
        parts.append(
            " ".join(code(value) if value != "" else "unset" for value in node["enum"])
        )
    if "minimum" in node or "maximum" in node:
        parts.append(
            f"{node['minimum']} to {node['maximum']}"
            if "maximum" in node
            else f"{node['minimum']} or more"
        )
    if "minItems" in node:
        parts.append(f"at least {node['minItems']}")
    return ", ".join(parts)


# value: the placeholder a schema map's free key reads as, by the path of the map.
PLACEHOLDERS = {
    "runtime": "<workload>",
    "storage": "<volume>",
    "environments": "<environment>",
    "health.probes": "<workload>",
}
# invariant: an environment repeats the four base sections and `defaults.workload` a workload:
# the table names the repetition once instead of printing every key again.
REPEATS = {
    "environments.<environment>.runtime": "the keys of `runtime.<workload>`, merged over the base",
    "environments.<environment>.storage": "the keys of `storage`, merged over the base",
    "environments.<environment>.connections": "the keys of `connections`; a list replaces the base's",
    "environments.<environment>.health": "the keys of `health`; a list replaces the base's",
    "defaults.workload": "the keys of `runtime.<workload>`: what every workload starts from",
}


def walk(node, path, required, schema, rows):
    node = resolve(node, schema)
    if path:
        if path in REPEATS:
            rows.append((path, "object", "", REPEATS[path]))
            return
        rows.append(
            (path, kind(node), allowed(node, required), node.get("description", ""))
        )
    wanted = set(node.get("required", []))
    for name, child in node.get("properties", {}).items():
        walk(child, f"{path}.{name}" if path else name, name in wanted, schema, rows)
    extra = node.get("additionalProperties")
    if isinstance(extra, dict):
        walk(extra, f"{path}.{PLACEHOLDERS.get(path, '<key>')}", False, schema, rows)
    if isinstance(node.get("items"), dict):
        walk(node["items"], f"{path}[]", False, schema, rows)
    for index, option in enumerate(node.get("oneOf", [])):
        option = resolve(option, schema)
        if option.get("properties"):
            for name, child in option["properties"].items():
                walk(
                    child,
                    f"{path}.{name}",
                    name in set(option.get("required", [])),
                    schema,
                    rows,
                )


def schema_rows():
    schema = json.loads((CHART / "values.schema.json").read_text())
    rows = []
    walk(schema, "", False, schema, rows)
    unique = {}
    for row in rows:
        unique.setdefault(row[0], row)
    return [
        row for row in unique.values() if not row[0].endswith("[]") or row[2] or row[3]
    ]


def render_manifest_keys():
    defaults = read(CHART / "values.yaml")["defaults"]["workload"]
    rows = []
    for path, sort, constraint, description in schema_rows():
        default = ""
        if path.startswith("runtime.<workload>."):
            value = defaults
            for part in path.split(".")[2:]:
                value = value.get(part) if isinstance(value, dict) else None
            if value not in (None, "", [], {}) and not isinstance(value, dict):
                default = code(str(value).lower() if isinstance(value, bool) else value)
        # hazard: the published schema still describes the pre-3.0 volume layout.
        note = (
            "[Storage](#storage)"
            if path == "storage.<volume>.path"
            else plain(description)
        )
        rows.append((code(path), sort, constraint, default, note))
    return table(("Key", "Type", "Allowed", "Default", "Schema's note"), rows)


if __name__ == "__main__":
    views = {
        "services": render_services,
        "hosts": render_hosts,
        "manifest": render_manifest_keys,
        "secrets": render_synced_secrets,
    }
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("view", choices=views)
    print(views[parser.parse_args().view]())
