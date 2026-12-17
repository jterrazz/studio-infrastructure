# invariant: run inside Grafana's alerts sidecar (python, the chart's admin credentials,
# Grafana on localhost, the rule files the sidecar wrote in FOLDER). Brings Grafana's
# folders back to the tree the charts derive (Services/<capability>/<service>,
# Applications/<app>, Host, ADR-041); prints one line per change, nothing when there is none:
#   1. deletes every rule a file once provisioned and no file provides any more;
#   2. merges twin folders, two of one title under one parent, into the one holding rules; a twin
#      that holds content of its own (rules, dashboards, library panels) is left and named;
#   3. deletes, deepest first, every folder left with no dashboard, rule, library panel or child.
# invariant: never fails on what it finds: a folder Grafana refuses to delete is named and left,
# the next run judges it again. Idempotent: a second run deletes nothing and names only what it left.
# hazard: a provisioned dashboard refuses the API's DELETE (400 "provisioned dashboard cannot be
# deleted"), and so does a folder that holds one: no call here ever deletes a dashboard.
# outside: nothing else removes what provisioning left behind. A sidecar creates a missing folder
# by title and never deletes one; a removed rule file leaves its rules evaluating in the database;
# and on a fresh database the dashboard and alert provisioners race into twin folders of one title
# (2026-10-26 repave). A unit that moves folder (2.2.0 of charts/manifest, the platform's move to
# Host in 2.3.0, a renamed owner, a capability change) leaves its old folder empty, which step 3 removes.
import base64
import glob
import json
import os
import sys
import time
import urllib.error
import urllib.request

username = os.environ.get("GRAFANA_API_USERNAME")
password = os.environ.get("GRAFANA_API_PASSWORD")
if not username or not password:
    raise SystemExit(
        "Grafana alerts sidecar needs GRAFANA_API_USERNAME and GRAFANA_API_PASSWORD"
    )
AUTH = base64.b64encode(f"{username}:{password}".encode()).decode()
RULES_DIR = os.environ.get("FOLDER", "/etc/grafana/provisioning/alerting")
# value: Grafana beside the sidecar; another only for src/kubernetes/services/telemetry/grafana/tests/grafana-folders.test.sh.
GRAFANA = os.environ.get("GRAFANA_FOLDERS_URL", "http://localhost:3000")


def call(method, path, body=None):
    request = urllib.request.Request(
        GRAFANA + path,
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Authorization": "Basic " + AUTH, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read() or b"null")


def provided_uids():
    """Every rule uid a file of the sidecar's folder names, read as text: a uid is one line."""
    uids = []
    for path in glob.glob(os.path.join(RULES_DIR, "*.yaml")) + glob.glob(
        os.path.join(RULES_DIR, "*.yml")
    ):
        with open(path, encoding="utf-8") as handle:
            lines = handle.readlines()
            if not any(line.startswith("groups:") for line in lines):
                continue
            for line in lines:
                key, _, value = line.strip().lstrip("- ").partition(":")
                if key == "uid" and value.strip():
                    uids.append(value.strip().strip("'\""))
    return uids


# 1. Orphaned rules. hazard: never on an empty folder of files: a sidecar that has not written yet
# would read as "no rule is provided" and delete them all.
# invariant: only rules a FILE provisioned; a rule made in the UI or the API is never touched. A
# file-provisioned rule refuses the API's DELETE, so a deleteRules document is reloaded once and removed.
expected = json.loads(sys.argv[1])
provided = provided_uids()
if (
    not expected
    or len(set(expected)) != len(expected)
    or sorted(provided) != sorted(expected)
):
    raise SystemExit("Alert files differ from delivered ConfigMaps. Refusing cleanup.")


def active(rules):
    return {
        rule["uid"]
        for rule in rules
        if rule.get("provenance") == "file" and not rule.get("isPaused")
    }


rules = call("GET", "/api/v1/provisioning/alert-rules")
if set(expected) - active(rules):
    raise SystemExit("Grafana has missing or paused rules. Refusing cleanup.")
orphans = [
    r for r in rules if r.get("provenance") == "file" and r["uid"] not in provided
]
if provided and orphans:
    cleanup = os.path.join(RULES_DIR, "zz-grafana-folders-cleanup.yaml")
    try:
        with open(cleanup, "w", encoding="utf-8") as handle:
            json.dump(
                {
                    "apiVersion": 1,
                    "deleteRules": [
                        {"orgId": r["orgID"], "uid": r["uid"]} for r in orphans
                    ],
                },
                handle,
            )
        call("POST", "/api/admin/provisioning/alerting/reload")
    finally:
        os.remove(cleanup)
    call("POST", "/api/admin/provisioning/alerting/reload")
    for rule in orphans:
        print(f"deleted rule {rule['uid']}: no file provides it")
    rules = call("GET", "/api/v1/provisioning/alert-rules")


if active(rules) != set(expected) or any(
    r.get("provenance") == "file" and r.get("isPaused") for r in rules
):
    raise SystemExit("Grafana alert UIDs still differ from the delivered rules.")


def children(parent):
    query = "/api/folders?limit=1000" + (f"&parentUid={parent}" if parent else "")
    return call("GET", query)


def holds_content(uid, ruled, libraries):
    return (
        uid in ruled
        or uid in libraries
        or call("GET", f"/api/search?type=dash-db&folderUIDs={uid}")
    )


libraries = {
    e.get("folderUid")
    for e in call("GET", "/api/library-elements?perPage=1000")["result"]["elements"]
}


# 2. Twins. invariant: the rules' folder is kept, since rules move only at a reload. A twin is
# deleted only when it holds nothing of its own (its subfolders are moved to the kept one first).
# A twin that holds rules, dashboards or library panels stays and is named: its dashboards are
# provisioned and cannot be deleted by the API, and a unit that renders into its derived path
# (charts/manifest 2.2.0) takes them out, after which a later run merges or prunes the empty twin.
# Seen in production (2026-12-15): two root `studio-prober`, one with the provisioned dashboard,
# the other with the 5 rules, from the 2026-10-26 repave's race.
def merge_twins(parent):
    ruled = {rule["folderUID"] for rule in rules}
    by_title = {}
    for folder in children(parent):
        by_title.setdefault(folder["title"], []).append(folder)
    for twins in by_title.values():
        kept = twins[:1]
        if len(twins) > 1:
            twins.sort(key=lambda f: (f["uid"] not in ruled, f["uid"]))
            kept = twins[:1]
            for twin in twins[1:]:
                held = []
                if twin["uid"] in ruled:
                    held.append("rules")
                if call("GET", f"/api/search?type=dash-db&folderUIDs={twin['uid']}"):
                    held.append("dashboards")
                if twin["uid"] in libraries:
                    held.append("library panels")
                if held:
                    print(
                        f"left twin folder {twin['title']} ({twin['uid']}) beside {twins[0]['uid']}: it holds "
                        f"{' and '.join(held)}; it empties when its unit renders into its derived path"
                    )
                    kept.append(twin)
                    continue
                try:
                    for child in children(twin["uid"]):
                        call(
                            "POST",
                            f"/api/folders/{child['uid']}/move",
                            {"parentUid": twins[0]["uid"]},
                        )
                    call("DELETE", f"/api/folders/{twin['uid']}")
                except urllib.error.HTTPError as error:
                    print(
                        f"left twin folder {twin['title']} ({twin['uid']}): Grafana answered {error.code} {error.read()[:200]!r}"
                    )
                    kept.append(twin)
                    continue
                print(
                    f"deleted twin folder {twin['title']} ({twin['uid']}), kept {twins[0]['uid']}"
                )
        for folder in kept:
            merge_twins(folder["uid"])


merge_twins(None)


# 3. Empty folders, children before their parent, so an emptied path disappears whole.
def prune(parent):
    ruled = {rule["folderUID"] for rule in rules}
    for folder in children(parent):
        prune(folder["uid"])
        if children(folder["uid"]) or holds_content(folder["uid"], ruled, libraries):
            continue
        try:
            call("DELETE", f"/api/folders/{folder['uid']}")
        except urllib.error.HTTPError as error:
            print(f"kept folder {folder['title']} ({folder['uid']}): {error.code}")
            continue
        print(f"deleted empty folder {folder['title']} ({folder['uid']})")


# outside: a dashboard moved at the last provisioning walk may still read as in its old folder.
time.sleep(1)
prune(None)
