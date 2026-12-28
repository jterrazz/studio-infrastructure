"""Forward only the metadata needed to distinguish secret reads and rejected requests."""

import hashlib
import json
import os
from datetime import UTC, datetime, timedelta
from pathlib import Path


def fingerprint(value):
    return hashlib.sha256(value.encode()).hexdigest()[:20]


def project(event):
    if event.get("stage") != "ResponseComplete":
        return None
    status = event.get("responseStatus") or {}
    code = int(status.get("code", 0))
    ref = event.get("objectRef") or {}
    verb = event.get("verb")
    if code >= 400 and "denied request" in status.get("message", ""):
        kind = "admission-denied"
    elif code in (401, 403):
        kind = "access-denied"
    elif ref.get("resource") == "secrets" and verb in ("get", "list"):
        kind = "secret-read"
    else:
        return None
    # hazard: even a URI, annotation, username or resource name can carry arbitrary input.
    user = event.get("user", {}).get("username", "")
    target = "/".join(ref.get(field, "") for field in ("namespace", "resource", "name"))
    stamp = datetime.fromisoformat(event["stageTimestamp"]).isoformat()
    return f"studio-audit {kind} {stamp} status={code} actor={fingerprint(user)} target={fingerprint(target)} id={fingerprint(event['auditID'])}\n"


def collect(logs, local, archive):
    os.umask(0o077)
    for folder in (local, archive):
        folder.mkdir(exist_ok=True, mode=0o700)
    cursor = local / "position"
    state = json.loads(cursor.read_text()) if cursor.exists() else {}
    today = datetime.now(UTC).date()
    current = logs / "audit.log"
    files = sorted(logs.glob("audit-*.log")) + [current]
    # invariant: start with the live file, then finish a rotated file before moving on.
    if not state:
        files = [current]
    elif state["inode"] not in [f.stat().st_ino for f in files]:
        raise RuntimeError("The audit cursor fell behind rotation")
    for path in files:
        with path.open("rb") as source:
            inode = os.fstat(source.fileno()).st_ino
            if state and state["inode"] != inode:
                continue
            source.seek(state.get("offset", 0))
            state = {}
            rows = []
            offset = source.tell()
            for line in source:
                if not line.endswith(b"\n"):
                    break
                record = project(json.loads(line))
                if record:
                    rows.append(record)
                offset = source.tell()
            for folder in (archive, local):
                if rows:
                    with (folder / f"{today}.log").open("a") as out:
                        out.writelines(rows)
                        out.flush()
                        os.fsync(out.fileno())
                for old in folder.glob("????-??-??.log"):
                    if old.stem < str(today - timedelta(days=30)):
                        old.unlink()
            tmp = cursor.with_suffix(".tmp")
            tmp.write_text(json.dumps({"inode": inode, "offset": offset}))
            tmp.replace(cursor)


if __name__ == "__main__":
    volumes = Path("/srv/studio/volumes").resolve(strict=True)
    if not volumes.is_relative_to("/mnt/mac/Users"):
        raise RuntimeError("Mac archive unavailable")
    collect(
        Path("/var/lib/rancher/k3s/server/logs"),
        Path("/var/log/studio-audit"),
        Path(os.environ["STUDIO_AUDIT_ARCHIVE"]),
    )
