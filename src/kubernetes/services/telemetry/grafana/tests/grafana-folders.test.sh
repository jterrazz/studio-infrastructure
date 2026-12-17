#!/bin/bash
# invariant: the deploy's last Grafana task (roles/platform_releases, grafana-folders.py) never fails on what
# Grafana holds, and converges: run against a stand-in of Grafana's folder, search and provisioning
# API that refuses what Grafana refuses (a folder holding a provisioned dashboard or a rule: 400),
# from the states production has known, its units renamed to synthetic ones (the platform names no
# application it does not grant; the shapes are what count):
#   - production on 2026-12-15: two root `contract-probe-prober`, one holding only the provisioned
#     dashboard, the other the 5 rules; two orphaned `contract-probe-retired` rules; flat folders;
#   - after the units render into their derived paths (charts/manifest 2.2.0): flat folders empty;
#   - an empty-state rebuild whose race made twins that hold dashboards (`Applications` twice,
#     `Applications/contract-probe-api` twice: dashboards in one, the rule in the other);
#   - a twin holding a dashboard made by hand (not provisioned): never deleted with its folder;
#   - the platform unit's move to the host level (charts/manifest 2.3.0): `Services/telemetry/platform`
#     to `Host`, its rules moved before its dashboards, then both, then a rebuild racing `Host` twins.
# Each run exits 0, deletes nothing that holds content, and a second run deletes nothing.
#
#   ./src/kubernetes/services/telemetry/grafana/tests/grafana-folders.test.sh
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../../.." && pwd)"
SCRIPT="$ROOT/src/kubernetes/services/telemetry/grafana/hooks/folders.py"
for tool in python3 helmfile yq jq; do
    command -v "$tool" >/dev/null || {
        echo "✗ $tool is required"; exit 1
    }
done

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else
        failures=$((failures + 1))
        echo "  ✗ $1"
    fi
}
has() { grep -q -- "$2" "$1" || {
    echo "      no line matches: $2"
    sed 's/^/      | /' "$1"; return 1
}; }
lacks() { ! grep -q -- "$2" "$1" || {
    echo "      a line matches: $2"
    sed 's/^/      | /' "$1"; return 1
}; }
equals() { [ "$1" = "$2" ] || {
    echo "      expected: $2"
    echo "      actual:   $1"; return 1
}; }

work=$(mktemp -d)
server=""
trap '[ -z "$server" ] || kill "$server" 2>/dev/null || true; rm -rf "$work"' EXIT

# invariant: run with only the admin variable names the pinned chart gives the alerts sidecar.
# Hard-coded names in the fixture would hide a rename until the first deploy.
pod=$(NODE_NAME="test" \
    helmfile --file "$ROOT/src/kubernetes/helmfile.yaml.gotmpl" --selector name=grafana template --skip-tests |
    yq -e -o=json -I=0 'select(.kind == "Deployment" and .metadata.name == "grafana")
        | .spec.template')
contact="$ROOT/src/kubernetes/services/telemetry/grafana/upstream/contact-point-slack.yaml"
checksum=$(python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())' <"$contact")
observed=$(jq -r '.metadata.annotations["checksum/contact-point"]' <<<"$pod")
check "a contact template change rolls the Grafana pod" equals "${observed}" "$checksum"
sidecar=$(jq -e '.spec.containers[] | select(.name == "grafana-sc-alerts") | .env' <<<"$pod")
username=$(jq -er '.[] | select(.valueFrom.secretKeyRef.name == "grafana-secrets" and .valueFrom.secretKeyRef.key == "admin-user") | .name' <<<"$sidecar")
password=$(jq -er '.[] | select(.valueFrom.secretKeyRef.name == "grafana-secrets" and .valueFrom.secretKeyRef.key == "admin-password") | .name' <<<"$sidecar")

# outside: the stand-in of Grafana: Grafana's state in $work/state.json (folders, dashboards, rules), served on a free
# port, with Grafana's refusals. A reload applies every deleteRules of the rule files' folder.
cat >"$work/grafana.py" <<'EOF'
import base64, glob, json, os, sys, urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer
STATE, RULES_DIR = sys.argv[1], sys.argv[2]
def load(): return json.load(open(STATE))
def save(s): json.dump(s, open(STATE, "w"))
def subtree(s, uid):
    out = [uid]
    for f in s["folders"]:
        if f["parent"] == uid: out += subtree(s, f["uid"])
    return out
class H(BaseHTTPRequestHandler):
    def parse_request(self):
        if not super().parse_request(): return False
        if self.headers.get("Authorization") != "Basic " + base64.b64encode(b"operator:test").decode():
            self.send_error(401)
            return False
        return True
    def log_message(self, *a): pass
    def reply(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        s, u = load(), urllib.parse.urlparse(self.path); q = dict(urllib.parse.parse_qsl(u.query))
        if u.path == "/api/folders":
            if q.get("parentUid") and q["parentUid"] not in [f["uid"] for f in s["folders"]]:
                return self.reply(404, {"message": "folder not found"})
            return self.reply(200, [{"uid": f["uid"], "title": f["title"]} for f in s["folders"] if f["parent"] == q.get("parentUid")])
        if u.path == "/api/search":
            return self.reply(200, [{"uid": d["uid"], "title": d["title"]} for d in s["dashboards"] if d["folder"] == q.get("folderUIDs")])
        if u.path == "/api/v1/provisioning/alert-rules":
            return self.reply(200, [{"uid": r["uid"], "orgID": 1, "folderUID": r["folder"], "provenance": "file"} for r in s["rules"]])
        if u.path == "/api/library-elements":
            return self.reply(200, {"result": {"elements": []}})
        self.reply(404, {"message": "not found"})
    def do_POST(self):
        s, u = load(), urllib.parse.urlparse(self.path)
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"null")
        if u.path == "/api/admin/provisioning/alerting/reload":
            gone = set()
            for p in glob.glob(os.path.join(RULES_DIR, "*.yaml")):
                doc = json.load(open(p)) if open(p).read(1) == "{" else {}
                gone |= {r["uid"] for r in doc.get("deleteRules", [])}
            s["rules"] = [r for r in s["rules"] if r["uid"] not in gone]; save(s)
            return self.reply(200, {"message": "reloaded"})
        if u.path.startswith("/api/folders/") and u.path.endswith("/move"):
            uid = u.path.split("/")[3]
            for f in s["folders"]:
                if f["uid"] == uid: f["parent"] = body["parentUid"]
            save(s); return self.reply(200, {})
        self.reply(404, {"message": "not found"})
    def do_DELETE(self):
        s, uid = load(), self.path.split("/")[3]
        tree = subtree(s, uid)
        if any(d["folder"] in tree and d["provisioned"] for d in s["dashboards"]):
            return self.reply(400, {"message": "provisioned dashboard cannot be deleted"})
        if any(r["folder"] in tree for r in s["rules"]):
            return self.reply(400, {"message": "folder cannot be deleted: folder contains alert rules"})
        s["log"].append("deleted folder " + uid)
        s["log"] += ["deleted dashboard " + d["uid"] for d in s["dashboards"] if d["folder"] in tree]
        s["folders"] = [f for f in s["folders"] if f["uid"] not in tree]
        s["dashboards"] = [d for d in s["dashboards"] if d["folder"] not in tree]
        save(s); self.reply(200, {"message": "deleted"})
srv = HTTPServer(("127.0.0.1", 0), H)
print(srv.server_address[1], flush=True)
srv.serve_forever()
EOF

mkdir -p "$work/rules"
: >"$work/state.json"
python3 "$work/grafana.py" "$work/state.json" "$work/rules" >"$work/port" &
server=$!
disown "$server"
for _ in $(seq 50); do
    [ -s "$work/port" ] && break
    sleep 0.1
done
GRAFANA_FOLDERS_URL="http://127.0.0.1:$(cat "$work/port")"
sidecar_env=(env -i "PATH=$PATH" "GRAFANA_FOLDERS_URL=$GRAFANA_FOLDERS_URL" "FOLDER=$work/rules"
    "$username=operator" "$password=test")

# invariant: `state <json>` is all Grafana holds; `provide <uid...>` is every rule file the sidecar wrote.
state() { python3 -c 'import json,sys; s=json.loads(sys.argv[1]); s.setdefault("log", []); json.dump(s, open(sys.argv[2], "w"))' "$1" "$work/state.json"; }
provide() {
    expected=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$@")
    rm -f "$work/rules"/*.yaml
    printf 'groups:\n' >"$work/rules/units.yaml"
    for uid in "$@"; do printf '  - uid: %s\n' "$uid" >>"$work/rules/units.yaml"; done
}
run() {
    local code=0
    "${sidecar_env[@]}" python3 "$SCRIPT" "$expected" >"$work/$1.out" 2>"$work/$1.err" || code=$?
    echo "$code" >"$work/$1.code"
}
q() { python3 -c "import json,sys; s=json.load(open('$work/state.json')); print($1)"; }
tree() { q '" ".join(sorted(f["title"] + "@" + str(next((p["title"] for p in s["folders"] if p["uid"] == f["parent"]), "")) for f in s["folders"]))'; }

PROBER_RULES="contract-probe-check-failing contract-probe-prober-silent contract-probe-prober-blind contract-probe-prober-empty contract-probe-prober-refusing"

echo "grafana-folders.py"
# outside: 1. production, 2026-12-15, after infra#32's deploy moved platform and cli-proxy-api
state '{"folders": [
  {"uid": "sv", "title": "Services", "parent": null}, {"uid": "te", "title": "telemetry", "parent": "sv"},
  {"uid": "pl", "title": "platform", "parent": "te"}, {"uid": "ai", "title": "ai", "parent": "sv"},
  {"uid": "cp", "title": "cli-proxy-api", "parent": "ai"},
  {"uid": "oldpl", "title": "platform", "parent": null}, {"uid": "oldcp", "title": "cli-proxy-api", "parent": null},
  {"uid": "si", "title": "contract-probe-retired", "parent": null},
  {"uid": "sa", "title": "contract-probe-api", "parent": null}, {"uid": "jw", "title": "contract-probe-web", "parent": null},
  {"uid": "ag7crwuhnfx1cd", "title": "contract-probe-prober", "parent": null},
  {"uid": "ag7crwuimehvkb", "title": "contract-probe-prober", "parent": null}],
 "dashboards": [
  {"uid": "host-node", "title": "platform / Node", "folder": "pl", "provisioned": true},
  {"uid": "cli-proxy-api-service", "title": "cli-proxy-api / Service", "folder": "cp", "provisioned": true},
  {"uid": "contract-probe-api-service", "title": "contract-probe-api / Service", "folder": "sa", "provisioned": true},
  {"uid": "contract-probe-web-service", "title": "contract-probe-web / Service", "folder": "jw", "provisioned": true},
  {"uid": "contract-probe-prober-studio", "title": "contract-probe-prober / Studio", "folder": "ag7crwuhnfx1cd", "provisioned": true}],
 "rules": [
  {"uid": "host-node-disk", "folder": "pl"}, {"uid": "cli-proxy-api-refresh-failing", "folder": "cp"},
  {"uid": "contract-probe-retired-refresh-failing", "folder": "si"}, {"uid": "contract-probe-retired-callers-failing", "folder": "si"},
  {"uid": "contract-probe-api-eventloop-lag", "folder": "sa"},
  {"uid": "contract-probe-check-failing", "folder": "ag7crwuimehvkb"}, {"uid": "contract-probe-prober-silent", "folder": "ag7crwuimehvkb"},
  {"uid": "contract-probe-prober-blind", "folder": "ag7crwuimehvkb"}, {"uid": "contract-probe-prober-empty", "folder": "ag7crwuimehvkb"},
  {"uid": "contract-probe-prober-refusing", "folder": "ag7crwuimehvkb"}]}'
# shellcheck disable=SC2086
provide host-node-disk cli-proxy-api-refresh-failing contract-probe-api-eventloop-lag $PROBER_RULES
printf 'contactPoints:\n  - uid: contact-only\n' >"$work/rules/contact.yaml"
saved=$expected
expected='["unrelated"]'
run partial
check "a partial sidecar cannot delete rules" has "$work/partial.err" "differ from delivered"
expected=$saved
printf '  - uid: replaced\n' >>"$work/rules/units.yaml"
expected=$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])+["replaced"]))' "$saved")
run stale
check "an unprovisioned UID blocks cleanup even with extra rules" has "$work/stale.err" "missing or paused"
observed=$(q 'len(s["log"])')
check "a failed comparison did not delete anything" equals "${observed}" 0
# shellcheck disable=SC2086
provide host-node-disk cli-proxy-api-refresh-failing contract-probe-api-eventloop-lag $PROBER_RULES
printf 'contactPoints:\n  - uid: contact-only\n' >"$work/rules/contact.yaml"
run prod
observed=$(cat "$work/prod.code")
check "authenticates with the rendered alerts sidecar environment" equals "${observed}" 0
observed=$(cat "$work/prod.err")
check "production's state: nothing on stderr" equals "${observed}" ""
check "the contract-probe-prober twin with the provisioned dashboard is left, and says why" has "$work/prod.out" "^left twin folder contract-probe-prober (ag7crwuhnfx1cd) beside ag7crwuimehvkb: it holds dashboards"
check "no DELETE reached a folder holding a provisioned dashboard" lacks "$work/prod.out" "kept folder"
check "the orphaned contract-probe-retired rules are deleted" has "$work/prod.out" "^deleted rule contract-probe-retired-callers-failing"
observed=$(grep -c '^deleted empty folder' "$work/prod.out")
check "the emptied flat folders are deleted" equals "${observed}" 3
observed=$(tree)
check "the tree after production's first run" equals "${observed}" "Services@ ai@Services cli-proxy-api@ai contract-probe-api@ contract-probe-prober@ contract-probe-prober@ contract-probe-web@ platform@telemetry telemetry@Services"
check "the deploy task reads it as changed (a deletion)" has "$work/prod.out" "^deleted "
observed=$(q 'len([l for l in s["log"] if "dashboard" in l])')
check "no dashboard was deleted" equals "${observed}" 0
run prod2
observed=$(cat "$work/prod2.code")
check "second run: exits 0" equals "${observed}" 0
check "second run: deletes nothing (idempotent)" lacks "$work/prod2.out" "^deleted "
check "second run: names the twin it leaves" has "$work/prod2.out" "^left twin folder contract-probe-prober (ag7crwuhnfx1cd)"

# outside: 2. the applications deployed on 2.2.0: contract-probe-prober, contract-probe-api and contract-probe-web render into
# Applications/<app>; their flat folders, the twins included, are empty
observed=$(q 'json.dumps(s)' | python3 -c '
import json, sys
s = json.load(sys.stdin)
s["folders"] += [{"uid": "ap", "title": "Applications", "parent": None}, {"uid": "apsp", "title": "contract-probe-prober", "parent": "ap"},
                 {"uid": "apsa", "title": "contract-probe-api", "parent": "ap"}, {"uid": "apjw", "title": "contract-probe-web", "parent": "ap"}]
move = {"ag7crwuhnfx1cd": "apsp", "ag7crwuimehvkb": "apsp", "sa": "apsa", "jw": "apjw"}
for d in s["dashboards"]: d["folder"] = move.get(d["folder"], d["folder"])
for r in s["rules"]: r["folder"] = move.get(r["folder"], r["folder"])
print(json.dumps(s))')
state "${observed}"
run moved
observed=$(cat "$work/moved.code")
check "after the applications move: exits 0" equals "${observed}" 0
observed=$(grep -c 'contract-probe-prober (ag7crwu' "$work/moved.out")
check "the empty contract-probe-prober twin is deleted, then the other one" equals "${observed}" 2
observed=$(tree)
check "the tree once every unit moved" equals "${observed}" "Applications@ Services@ ai@Services cli-proxy-api@ai contract-probe-api@Applications contract-probe-prober@Applications contract-probe-web@Applications platform@telemetry telemetry@Services"
run moved2
observed=$(cat "$work/moved2.out")
check "then: a run prints nothing" equals "${observed}" ""

# outside: 3. an empty-state rebuild whose race made twins holding dashboards, at every level
state '{"folders": [
  {"uid": "a1", "title": "Applications", "parent": null}, {"uid": "a2", "title": "Applications", "parent": null},
  {"uid": "a1s", "title": "contract-probe-api", "parent": "a1"}, {"uid": "a2s", "title": "contract-probe-api", "parent": "a2"},
  {"uid": "a2w", "title": "contract-probe-site", "parent": "a2"}, {"uid": "h1", "title": "hand", "parent": null},
  {"uid": "h2", "title": "hand", "parent": null}],
 "dashboards": [
  {"uid": "contract-probe-api-service", "title": "contract-probe-api / Service", "folder": "a2s", "provisioned": true},
  {"uid": "contract-probe-site-service", "title": "contract-probe-site / Service", "folder": "a2w", "provisioned": true},
  {"uid": "by-hand", "title": "made in the UI", "folder": "h2", "provisioned": false}],
 "rules": [{"uid": "contract-probe-api-eventloop-lag", "folder": "a1s"}]}'
provide contract-probe-api-eventloop-lag
run rebuilt
observed=$(cat "$work/rebuilt.code")
check "twins holding dashboards: exits 0" equals "${observed}" 0
observed=$(cat "$work/rebuilt.err")
check "twins holding dashboards: nothing on stderr" equals "${observed}" ""
check "the Applications/contract-probe-api twin with the dashboard is left, and says why" has "$work/rebuilt.out" "^left twin folder contract-probe-api (a2s) beside a1s: it holds dashboards"
observed=$(q '[d["uid"] for d in s["dashboards"] if d["folder"] == "h2"]')
check "a twin holding a dashboard made by hand is left, its dashboard kept" equals "${observed}" "['by-hand']"
observed=$(q 'len([l for l in s["log"] if "dashboard" in l])')
check "no dashboard was deleted" equals "${observed}" 0
check "the empty hand twin is deleted" has "$work/rebuilt.out" "^deleted empty folder hand (h1)"
run rebuilt2
observed=$(cat "$work/rebuilt2.code")
check "second run: exits 0, deletes nothing" equals "${observed} $(grep -c '^deleted ' "$work/rebuilt2.out" || true)" "0 0"

# outside: 4. the platform unit moves to the host level (charts/manifest 2.3.0), from production's tree
# of 2026-12-15 evening. The rules reload first; the dashboards follow at the sidecar's next write.
PLATFORM_RULES="host-node-disk host-mac-disk host-node-memory host-pod-crashloop host-deployment-unavailable host-scrape-target-down host-certificate-expiring host-snapshot-stale host-export-stale"
prod_evening() { # $1: the folder of the platform's rules, $2: the folder of its dashboards
    python3 -c '
import json, sys
rules, boards = sys.argv[1], sys.argv[2]
s = {"folders": [
  {"uid": "sv", "title": "Services", "parent": None}, {"uid": "te", "title": "telemetry", "parent": "sv"},
  {"uid": "pl", "title": "platform", "parent": "te"}, {"uid": "ai", "title": "ai", "parent": "sv"},
  {"uid": "cp", "title": "cli-proxy-api", "parent": "ai"}, {"uid": "ap", "title": "Applications", "parent": None},
  {"uid": "apsp", "title": "contract-probe-prober", "parent": "ap"}, {"uid": "sw", "title": "contract-probe-legacy", "parent": None}],
 "dashboards": [{"uid": "platform-" + k, "title": "platform / " + k.title(), "folder": boards, "provisioned": True}
                for k in ("cluster", "ingress", "node", "workload")]
  + [{"uid": "cli-proxy-api-service", "title": "cli-proxy-api / Service", "folder": "cp", "provisioned": True},
     {"uid": "contract-probe-prober-studio", "title": "contract-probe-prober / Studio", "folder": "apsp", "provisioned": True},
     {"uid": "contract-probe-legacy", "title": "contract-probe-legacy", "folder": "sw", "provisioned": True}],
 "rules": [{"uid": u, "folder": rules} for u in sys.argv[3].split()]
  + [{"uid": "cli-proxy-api-refresh-failing", "folder": "cp"}, {"uid": "contract-probe-check-failing", "folder": "apsp"}]}
if "ho" in (rules, boards): s["folders"].append({"uid": "ho", "title": "Host", "parent": None})
print(json.dumps(s))' "$1" "$2" "$PLATFORM_RULES"
}
# shellcheck disable=SC2086
provide $PLATFORM_RULES cli-proxy-api-refresh-failing contract-probe-check-failing
observed=$(prod_evening ho pl)
state "${observed}"
run host-mid
diagnostic=$(cat "$work/host-mid.err")
observed=$(cat "$work/host-mid.code")
check "host move, rules first: exits 0, nothing on stderr" equals "${observed} ${diagnostic}" "0 "
observed=$(tree)
check "host move, rules first: Services/telemetry/platform still holds the dashboards and stays" equals "${observed}" "Applications@ Host@ Services@ ai@Services cli-proxy-api@ai contract-probe-legacy@ contract-probe-prober@Applications platform@telemetry telemetry@Services"
observed=$(q 'len(s["rules"])')
check "host move, rules first: no rule deleted (the uids are kept)" equals "${observed}" 11
observed=$(prod_evening ho ho)
state "${observed}"
run host
observed=$(cat "$work/host.code")
check "host move: exits 0" equals "${observed}" 0
observed=$(grep '^deleted ' "$work/host.out" | tr '\n' ' ')
check "host move: platform, then telemetry, deleted; Services kept for ai" equals "${observed}" "deleted empty folder platform (pl) deleted empty folder telemetry (te) "
observed=$(tree)
check "host move: the tree" equals "${observed}" "Applications@ Host@ Services@ ai@Services cli-proxy-api@ai contract-probe-legacy@ contract-probe-prober@Applications"
observed=$(q 'len([d for d in s["dashboards"] if d["folder"] == "ho"]), len([r for r in s["rules"] if r["folder"] == "ho"])')
check "host move: the 4 dashboards and 9 rules are in Host" equals "${observed}" "4 9"
observed=$(q 'len([l for l in s["log"] if "dashboard" in l])')
check "host move: no dashboard was deleted" equals "${observed}" 0
run host2
observed=$(cat "$work/host2.out")
check "host move, second run: prints nothing" equals "${observed}" ""
# outside: an empty-state rebuild whose race made two `Host`: the dashboards in one, the rules in the other
observed=$(prod_evening ho ho | python3 -c '
import json, sys
s = json.load(sys.stdin)
s["folders"] = [f for f in s["folders"] if f["uid"] not in ("te", "pl")] + [{"uid": "ho2", "title": "Host", "parent": None}]
for d in s["dashboards"]:
    if d["uid"].startswith("platform-"): d["folder"] = "ho2"
print(json.dumps(s))')
state "${observed}"
run host-twins
check "Host twins: exits 0, the dashboards twin left and named" has "$work/host-twins.out" "^left twin folder Host (ho2) beside ho: it holds dashboards"
observed=$(q 'len([l for l in s["log"] if "dashboard" in l])')
check "Host twins: no dashboard was deleted" equals "${observed}" 0

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
