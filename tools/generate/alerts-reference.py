"""Generate the alert catalogue from rendered Records, the rule files CI tests and each owner's reasons."""

import argparse
import json
import os
import re
import runpy
import subprocess
from pathlib import Path

source = runpy.run_path("tools/checks/alerts.py")
root = source["ROOT"]
destination = Path("docs/reference/alerts.md")
APPS = "https://github.com/jterrazz"


def records():
    # invariant: ask the manifest chart for derived checks too. No upstream chart or cluster.
    manifests = subprocess.check_output(
        [
            "helmfile",
            "-f",
            root / "helmfile.yaml.gotmpl",
            "--selector",
            "chart=manifest",
            "template",
            "--skip-deps",
            "--skip-tests",
        ],
        env=dict(os.environ, NODE_NAME="test"),
    )
    rows = subprocess.check_output(
        ["yq", "-N", "-o=json", "-I=0", 'select(.kind == "Record")'], input=manifests
    )
    return [json.loads(row) for row in rows.splitlines()]


REPOSITORY = "https://github.com/jterrazz/studio-infrastructure/blob/main"


def entries(unit):
    # invariant: the owner's README is the one home of an alert's reason. One `### <name>` per
    # rule uid and per check name under `## Alerts`, each with a reason for the catalogue and a response for the runbook.
    text = (unit / "README.md").read_text()
    if "\n## Alerts\n" not in text:
        raise ValueError(f"{unit} needs an Alerts section")
    section = re.split(
        r"^## ", text.split("\n## Alerts\n", 1)[1], maxsplit=1, flags=re.MULTILINE
    )[0]
    found = {}
    for block in re.split(r"^### ", section, flags=re.MULTILINE)[1:]:
        name, _, body = block.partition("\n")
        name = name.strip().strip("`")
        reasons = [
            " ".join(part.split())
            for part in re.split(r"\n\s*\n", body)
            if part.lstrip().startswith("Why:")
        ]
        if name in found or len(reasons) != 1:
            raise ValueError(
                f"{unit}/README.md: `### {name}` needs exactly one `Why:` paragraph, once"
            )
        responses = [
            part.strip().removeprefix("Respond:").strip()
            for part in re.split(r"\n\s*\n", body)
            if part.lstrip().startswith("Respond:")
        ]
        if len(responses) != 1 or not responses[0]:
            raise ValueError(
                f"{unit}/README.md: `### {name}` needs one non-empty `Respond:` paragraph"
            )
        why = reasons[0].removeprefix("Why:").strip()
        # hazard: the reason lands in a table cell: a pipe would split the row.
        if not why or len(why) > 300 or "|" in why:
            raise ValueError(
                f"{unit}/README.md: the Why of {name} is empty, over 300 characters or holds a pipe"
            )
        found[name] = why
    return found


def runbook(unit, name):
    return f"{REPOSITORY}/{unit}/README.md#{name}"


def row(unit, found, used, name):
    if name not in found:
        raise ValueError(f"{unit}/README.md: no `### {name}` entry under Alerts")
    used.add(name)
    return (
        f"[{unit.name}]({REPOSITORY}/{unit}/README.md#alerts)",
        f"[`{name}`]({runbook(unit, name)})",
    )


def render():
    units = {
        source["read"](path)["identity"]["name"]: path.parent
        for path in [
            root / "host/manifest.yaml",
            *root.glob("services/*/*/manifest.yaml"),
        ]
    }
    reasons = {unit: entries(unit) for unit in units.values()}
    used = {unit: set() for unit in units.values()}
    checks, rules = [], []
    for record in records():
        unit = units.pop(record["metadata"]["name"])
        for check in record["spec"]["checks"]:
            level = check["level"]
            severity = check["severity"]
            if severity == "critical" and check["name"] != "tunnel-connected":
                raise ValueError(f"Unexpected critical check in {unit}")
            route = severity if level == "service" else "diagnostic"
            link, anchor = row(unit, reasons[unit], used[unit], check["name"])
            checks.append(
                f"| {link} | {anchor} | {check['type']} | {level} | {check['for']} | {route} | "
                f"{reasons[unit][check['name']]} |"
            )
    if units:
        raise ValueError(f"Missing Records for {sorted(units)}")
    for path, group in source["groups"]():
        unit = path.parents[2]
        for rule in group["rules"]:
            expected = runbook(unit, rule["uid"])
            if rule["annotations"].get("runbook_url") != expected:
                raise ValueError(f"{path}: {rule['uid']} needs runbook_url: {expected}")
            labels = rule["labels"]
            route = labels.get("severity", labels.get("purpose"))
            panel = rule["annotations"].get("__panelId__", "None")
            link, anchor = row(unit, reasons[unit], used[unit], rule["uid"])
            rules.append(
                f"| {link} | {anchor} | {rule['title']} | {route} | {group['interval']} | "
                f"{rule['for']} | {rule['noDataState']} | {rule['execErrState']} | {panel} | "
                f"{reasons[unit][rule['uid']]} |"
            )
    # hazard: an entry that names no rule and no check is a runbook nobody can be sent to.
    orphans = sorted(
        f"{unit}: {name}"
        for unit, found in reasons.items()
        for name in set(found) - used[unit]
    )
    if orphans:
        raise ValueError(f"Alerts entries that name no rule or check: {orphans}")
    return f"""# Alerts

The catalogue of every rule and check this repository owns, each with the reason it
exists. Generated by `make generate` from the rule files, the Records the manifest
chart renders and the `Why:` line of each owner's README. Never edit it: change the
source, regenerate, and `make check-alerts` refuses a stale copy.

> **For:** whoever received a notification, or is about to add one. **Before:**
> [Alerting](../concepts/alerting.md) for who is told what, [Health](../concepts/health.md)
> for what a check is. **Next:** [Respond to an alert](../guides/respond-to-an-alert.md),
> [Add an alert](../guides/add-an-alert.md).

## How to read a row

- **Owner** links the unit's `Alerts` section; the name links its own entry, which holds
  the first gesture and what proves recovery.
- **Route** is where the fact goes. `critical` posts to `#alerts-critical` and mentions
  the channel once; `warning` posts to `#alerts-warning`; `diagnostic` is a detail check,
  shown in Studio OS and never sent.
- **For** is how long the fact must hold before it counts. **Every** is the rule's
  evaluation interval; the prober runs each check every 60 seconds.
- **Empty** is what a rule does when its query returns no series: `NoData` says so in a
  message of its own, `OK` treats absence as healthy. **Error** is what a broken query
  does, always `Error`. **Panel** is the dashboard panel the message opens.

## {len(rules)} rules

A rule is Grafana's: a threshold on a series or a count of log lines, in the owner's
`telemetry/alerts/`. It names its culprit by a label.

| Owner | Rule | Signal | Route | Every | For | Empty | Error | Panel | Why |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
{chr(10).join(sorted(rules))}

## {len(checks)} checks

A check is the prober's: a declared promise of one unit, in `health.checks` of its
manifest, plus the checks the chart derives from a route or an MCP entry. Only a
`service` check reaches the one generic rule, `studio-check-failing`.

| Owner | Check | Type | Level | For | Route | Why |
| --- | --- | --- | --- | --- | --- | --- |
{chr(10).join(sorted(checks))}

## Applications and external monitors

Each application publishes its own [Record](records.md) per environment and keeps its
rules in its own repository, so its entries are in its README. Open the unit in Studio
OS for its current checks. See the
[prober]({APPS}/studio-prober/blob/main/README.md#alerts) (the generic rule and its own
four), the [relay]({APPS}/studio-alerts/blob/main/docs/README.md),
[signews-api]({APPS}/signews-api/blob/main/README.md#alerts),
[signews-web]({APPS}/signews-web/blob/main/README.md#alerts),
[jterrazz-web]({APPS}/jterrazz-web/blob/main/README.md#alerts) and
[Studio OS]({APPS}/studio-os/blob/main/README.md#alerts).

Better Stack has five public monitors and two heartbeats, **Alerting** and
**Infrastructure**. [Connect alert monitors](../guides/connect-alert-monitors.md)
lists their targets, deadlines and the separate CI webhook.
The request budgets of the public journeys are [the objectives](slo.md).
"""


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    generated = render()
    if parser.parse_args().check:
        if generated != destination.read_text():
            raise SystemExit("Run make generate and commit the resulting index")
    else:
        destination.write_text(generated)
