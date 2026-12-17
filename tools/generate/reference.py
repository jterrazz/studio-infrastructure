"""Write the generated regions of docs/reference/ from the files that own each fact.

value: a reference page whose source is a file is derived, never typed: names.yaml, the policy
tables, every unit's manifest, versions.yaml, the deploy's secret list and the manifest schema.
invariant: a page stays hand-written prose around `<!-- GENERATED:<name> -->` regions; this script
owns the regions alone, and `--check` (make check-reference) refuses a page that is behind its
source. Usage: reference.py [--check]
outside: yq reads every YAML file, as generate.sh does; nothing here needs helm or a cluster.
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KUBERNETES = ROOT / "src/kubernetes"
CHART = KUBERNETES / "charts/manifest"
PAGES = ROOT / "docs/reference"
GITHUB = "https://github.com/jterrazz/studio-infrastructure/blob/main"
# value: the worked examples of the names page, one unit per level.
EXAMPLES = {
    "service": ("analytics", "openpanel"),
    "application": ("signews-api", "prod"),
}


def read(path):
    # outside: yq warns about merge anchors on stderr at every call; it is shown on a failure alone.
    result = subprocess.run(
        ["yq", "-o=json", "-I=0", ".", str(path)],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        raise SystemExit(f"yq cannot read {path}: {result.stderr.strip()}")
    return json.loads(result.stdout)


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


def codes(values, empty="none"):
    return ", ".join(code(value) for value in values) or empty


def units():
    """Every unit of this tree: the host first, then the services by capability and name."""
    found = [
        {
            "capability": None,
            "dir": KUBERNETES / "host",
            **read(KUBERNETES / "host/manifest.yaml"),
        }
    ]
    for path in sorted(KUBERNETES.glob("services/*/*/manifest.yaml")):
        found.append(
            {"capability": path.parents[1].name, "dir": path.parent, **read(path)}
        )
    return found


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


def render_constants():
    grammar = names()
    rows = [
        (
            "`domain`",
            code(grammar["domain"]),
            "the founder's zone, under which every private host sits",
        ),
        (
            "`zones.tailnet`",
            code(grammar["zones"]["tailnet"]),
            "hosts reached over the tailnet alone",
        ),
        (
            "`zones.staging`",
            code(grammar["zones"]["staging"]),
            "an application's staging hosts, tailnet alone",
        ),
        (
            "`tunnel`",
            code(grammar["tunnel"]),
            "the name every public record is a CNAME of",
        ),
        (
            "`labels`",
            code(grammar["labels"]),
            "the prefix of every label and annotation the estate invents",
        ),
        (
            "`github.owner`, `github.id`",
            f"{code(grammar['github']['owner'])}, {code(grammar['github']['id'])}",
            "the account whose workflows the API server accepts, by name and by id",
        ),
        (
            "`cluster.node`",
            code(grammar["cluster"]["node"]),
            "the node, and the OrbStack machine",
        ),
        (
            "`cluster.api`",
            code(grammar["cluster"]["api"]),
            "the API server, on the tailnet",
        ),
        (
            "`cluster.oidcAudience`",
            code(grammar["cluster"]["oidcAudience"]),
            "the audience a deploy job asks GitHub for",
        ),
        (
            "`registry.host`",
            code(grammar["registry"]["host"]),
            "the registry every image reference starts with",
        ),
        (
            "`registry.charts`",
            code(grammar["registry"]["charts"]),
            "the repository the manifest chart is pushed to",
        ),
        ("`secrets.api`", code(grammar["secrets"]["api"]), "the Infisical instance"),
        (
            "`secrets.project`",
            code(grammar["secrets"]["project"]),
            "the project whose folders mirror the tree",
        ),
        (
            "`secrets.ciProject`",
            code(grammar["secrets"]["ciProject"]),
            "the project CI reads over GitHub OIDC",
        ),
    ]
    return table(("Key", "Value", "Names"), rows)


def render_patterns():
    grammar = names()
    rows = []
    for level, arguments in (
        ("host", ()),
        ("service", EXAMPLES["service"]),
        ("application", EXAMPLES["application"]),
    ):
        for key, what in (
            ("namespace", "namespace"),
            ("secrets", "Infisical folder"),
            ("volumes", "volume directory root"),
            ("folder", "Grafana folder"),
        ):
            pattern = grammar[level].get(key)
            if pattern is None:
                continue
            example = fill(pattern, arguments)
            rows.append((level, what, code(pattern), code(example)))
    return table(("Level", "Name of its", "Pattern", "Example"), rows)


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


def render_applications():
    grammar = names()
    rows = []
    for name, policy in sorted(
        read(KUBERNETES / "policy/applications.yaml")["applications"].items()
    ):
        repository = policy.get("repository", f"{grammar['github']['owner']}/{name}")
        paired = "paired by this line" if "repository" in policy else "its own name"
        rows.append(
            (
                code(name),
                codes([f"{env} ({mode})" for env, mode in policy["instances"].items()]),
                codes(application_hosts(policy)),
                codes(policy.get("grants", [])),
                f"{code(repository)} ({paired})",
            )
        )
    return table(
        ("Application", "Instances", "Hosts it may route", "Grants", "Deployed by"),
        rows,
    )


def render_cluster():
    cluster = read(KUBERNETES / "policy/cluster.yaml")
    security = cluster["podSecurity"]
    rows = [
        (
            "`environments`",
            codes(cluster["environments"]),
            "the environments an application may deploy to; any other fails admission",
        ),
        (
            "`podSecurity.default`",
            code(security["default"]),
            "the Pod Security level every namespace enforces",
        ),
    ]
    for capability, level in sorted(security.get("exceptions", {}).items()):
        rows.append(
            (
                f"`podSecurity.exceptions.{capability}`",
                code(level),
                f"the level of `{fill(names()['service']['namespace'], (capability,))}` alone",
            )
        )
    return table(("Key", "Value", "Grants"), rows)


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
        namespace = fill(grammar["service"]["namespace"], (capability,))
        sections.append(
            f"## {capability}\n\nNamespace `{namespace}`, secrets under "
            f"`{fill(grammar['service']['secrets'], (capability, '<service>'))}`.\n\n"
            + table(
                ("Unit", "Title", "What it is", "Runs", "Keeps", "Answers at"), rows
            )
        )
    return "\n\n".join(sections)


def render_tools():
    tools = read(ROOT / "versions.yaml")["tools"]
    rows = [
        (
            code(name),
            code(tool["version"]),
            tool.get("repository") or tool.get("package", "the runtime line"),
            "pinned by digest" if "sha256" in tool else "by version",
        )
        for name, tool in tools.items()
    ]
    return table(("Tool", "Version", "Upstream", "Download"), rows)


def render_collections():
    rows = [
        (
            code(entry["repository"].split("/")[-1]),
            code(entry["version"]),
            entry["repository"],
        )
        for entry in read(ROOT / "versions.yaml")["collections"]
    ]
    return table(("Ansible collection", "Version", "Upstream"), rows)


def render_charts():
    rows = []
    for name in ("manifest", "cluster"):
        chart = read(KUBERNETES / "charts" / name / "Chart.yaml")
        published = (
            "published to the registry, pinned by every application"
            if name == "manifest"
            else "installed by this repository alone, never published"
        )
        rows.append((code(name), code(chart["version"]), published))
    return table(("Chart", "Version", "Reach"), rows)


def render_deploy_secrets():
    variables = read(ROOT / "src/ansible/inventories/group_vars/all/deploy-secrets.yml")
    rows = []
    for entry in variables["infisical_secrets"]:
        project = entry.get("project", variables["infisical_project"])
        scope = "`site.yml` alone" if entry.get("scope") == "site" else "both playbooks"
        rows.append((code(project), code(entry["path"]), code(entry["key"]), scope))
    return table(("Project", "Folder", "Key", "Fetched by"), rows)


def template_keys(unit, source):
    return sorted(
        set(
            re.findall(
                r"\.([A-Za-z_][A-Za-z0-9_]*)\.Value", (unit["dir"] / source).read_text()
            )
        )
    )


def render_synced_secrets():
    grammar = names()
    rows = []
    for unit in units():
        folder = secrets_folder(unit, grammar)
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
                    merged[key] = {**merged[key], **value}
                else:
                    merged.setdefault(key, value)
        return merged
    return node


def kind(node):
    if "const" in node:
        return "constant"
    if "enum" in node:
        return "one of"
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


def check_manifest_prose(page):
    """Refuse a manifest page whose hand-written part never names a key the schema holds."""
    prose = re.sub(
        r"<!-- GENERATED:(\S+) -->.*?<!-- /GENERATED:\1 -->", "", page, flags=re.DOTALL
    )
    prose = re.sub(r"^```.*?^```", "", prose, flags=re.DOTALL | re.MULTILINE)
    spans = " ".join(re.findall(r"`([^`]+)`", prose))
    missing = sorted(
        {
            leaf
            for path, *_ in schema_rows()
            for leaf in [re.sub(r"\[\]$", "", path.split(".")[-1])]
            if not leaf.startswith("<")
            and not re.search(rf"(?<![A-Za-z]){re.escape(leaf)}(?![A-Za-z])", spans)
        }
    )
    if missing:
        raise SystemExit(
            f"docs/reference/manifest.md explains no key named: {', '.join(missing)}"
        )


REGIONS = {
    "names.md": {"constants": render_constants, "patterns": render_patterns},
    "hosts.md": {"hosts": render_hosts},
    "policy.md": {"applications": render_applications, "cluster": render_cluster},
    "services.md": {"services": render_services},
    "versions.md": {
        "tools": render_tools,
        "collections": render_collections,
        "charts": render_charts,
    },
    "secrets.md": {"deploy": render_deploy_secrets, "synced": render_synced_secrets},
    "manifest.md": {"keys": render_manifest_keys},
}


def rewrite(name, regions):
    page = (PAGES / name).read_text()
    for region, render in regions.items():
        pattern = re.compile(
            rf"(<!-- GENERATED:{region} -->\n).*?(<!-- /GENERATED:{region} -->)",
            re.DOTALL,
        )
        if not pattern.search(page):
            raise SystemExit(
                f"docs/reference/{name} holds no GENERATED:{region} region"
            )
        body = render()
        page = pattern.sub(
            lambda match, body=body: f"{match.group(1)}\n{body}\n\n{match.group(2)}",
            page,
        )
    return page


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    arguments = parser.parse_args()
    stale = []
    for name, regions in REGIONS.items():
        fresh = rewrite(name, regions)
        if name == "manifest.md":
            check_manifest_prose(fresh)
        if arguments.check:
            if fresh != (PAGES / name).read_text():
                stale.append(name)
        else:
            (PAGES / name).write_text(fresh)
    if stale:
        sys.exit(
            "stale generated regions, run make generate: "
            + ", ".join(f"docs/reference/{name}" for name in stale)
        )
    print(
        "reference pages " + ("match their sources" if arguments.check else "written")
    )


if __name__ == "__main__":
    main()
