#!/usr/bin/env python3
"""Inly Doctor — Mac fact collector (admin-inly-doctor).

Writes TESTING/reports/doctor/latest.json for Inly Admin to evaluate.
Does not start, stop, or reinstall the relay. Read-only besides the JSON it writes.
"""
from __future__ import annotations

import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]  # ios/
OUT_DIR = ROOT / "TESTING" / "reports" / "doctor"
EXPECTED_TEAM = "PSX3PDT778"
EXPECTED_CONTAINER = "iCloud.com.inly.hub.admin"
EXPECTED_APP = "com.inly.hub.admin"
RELAY_LABEL = "com.inly.adminrelay"
MODEL_BUNDLE = ROOT / "InlyHub" / "OnDeviceModel" / "InlySIModel.bundle"
MODEL_REQUIRED = ["model.safetensors", "config.json", "tokenizer.json", "value_probe.f16", "value_probe.json"]
EXPECTED_MODEL_BYTES = 968080210
ENTITLEMENTS = ROOT / "InlyAdmin" / "InlyAdmin" / "InlyAdmin.entitlements"
PROFILE_DIRS = [
    Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles",
    Path.home() / "Library/MobileDevice/Provisioning Profiles",
]


def run(cmd, timeout=20):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or ""), (p.stderr or "")
    except Exception as e:
        return 1, "", str(e)


def disk():
    # Prefer the Data volume's free space (the APFS container free space).
    st = os.statvfs("/System/Volumes/Data")
    free = st.f_bavail * st.f_frsize
    reclaim = []
    candidates = [
        ("/tmp/inly-living-art-dd", "Shared DerivedData; leave this if a test run is going"),
        ("/tmp/inly-screensearch-preview-dd", "Preview DerivedData"),
        ("/tmp/inly-refresh-uitest", "Older UI-test scratch"),
        (str(Path.home() / "Library/Developer/Xcode/DerivedData"), "Xcode DerivedData"),
        (str(Path.home() / "Library/Developer/CoreSimulator/Caches"), "Simulator caches"),
        (str(Path.home() / "Library/Caches/com.apple.dt.Xcode"), "Xcode caches"),
        ("/tmp/inly-sicore-netledger-dd", "InlySICore test scratch"),
    ]
    for path, note in candidates:
        if not os.path.exists(path):
            continue
        try:
            # du -sk is faster than walking in Python
            code, out, _ = run(["du", "-sk", path], timeout=30)
            if code != 0 or not out.strip():
                continue
            kb = int(out.split()[0])
            reclaim.append({"path": path, "bytes": kb * 1024, "note": note})
        except Exception:
            continue
    reclaim.sort(key=lambda r: -r["bytes"])
    run_active = False
    live = ROOT / "TESTING" / "reports" / "live" / "feed.jsonl"
    if live.exists():
        age = time.time() - live.stat().st_mtime
        run_active = age < 180
    return {"freeBytes": int(free), "reclaimable": reclaim[:8], "runActive": run_active}


def relay():
    code, out, _ = run(["launchctl", "list", RELAY_LABEL])
    loaded = code == 0 and RELAY_LABEL in out
    running = False
    pid = None
    # launchctl list prints a plist when asked for a label
    if loaded:
        try:
            # Also try `launchctl print gui/$UID/label` for PID
            code2, out2, _ = run(["launchctl", "print", f"gui/{os.getuid()}/{RELAY_LABEL}"])
            blob = out2 or out
            for line in blob.splitlines():
                line = line.strip()
                if line.startswith("pid =") or line.startswith('"PID"'):
                    digits = "".join(ch for ch in line if ch.isdigit())
                    if digits:
                        pid = int(digits)
                        running = True
                if "state = running" in line or "state = running" in line.lower():
                    running = True
        except Exception:
            pass
        if "PID" in out and not running:
            # default `launchctl list LABEL` is a plist
            try:
                data = plistlib.loads(out.encode() if isinstance(out, str) else out)
                pid = data.get("PID")
                running = bool(pid)
            except Exception:
                if '"PID"' in out or "PID" in out:
                    running = True
    def port_up(port):
        c, o, _ = run(["lsof", "-nP", f"-iTCP:{port}", "-sTCP:LISTEN"])
        return c == 0 and str(port) in o
    binary = Path.home() / ".local/bin/inlyadmin-relay"
    version = None
    older = False
    if binary.exists():
        mtime = datetime.fromtimestamp(binary.stat().st_mtime, tz=timezone.utc)
        # Present as America/New_York wall time in the version string.
        version = time.strftime("%-I:%M %p ET, %d %b %Y", time.localtime(binary.stat().st_mtime))
        # Source files newer than the installed binary mean Doctor / TestFeed are not live yet.
        src = ROOT / "Tools" / "InlyAdminRelay" / "Sources" / "InlyAdminRelay"
        newest = 0
        for p in src.glob("*.swift"):
            newest = max(newest, p.stat().st_mtime)
        older = newest > binary.stat().st_mtime + 1
    return {
        "label": RELAY_LABEL,
        "loaded": loaded,
        "running": running,
        "pid": pid,
        "version": version,
        "listening8737": port_up(8737),
        "listening8738": port_up(8738),
        "binaryOlderThanSource": older,
    }


def _decode_profile(path: Path):
    code, out, err = run(["security", "cms", "-D", "-i", str(path)], timeout=15)
    if code != 0 or not out.strip():
        return None
    try:
        return plistlib.loads(out.encode())
    except Exception:
        return None


def signing():
    expected_keys = {
        "com.apple.developer.healthkit",
        "com.apple.developer.applesignin",
        "com.apple.developer.icloud-services",
        "com.apple.developer.icloud-container-identifiers",
        "com.apple.developer.weatherkit",
    }
    file_ents = {}
    if ENTITLEMENTS.exists():
        try:
            file_ents = plistlib.loads(ENTITLEMENTS.read_bytes())
        except Exception:
            file_ents = {}
    best = None
    for folder in PROFILE_DIRS:
        if not folder.exists():
            continue
        for p in folder.glob("*.mobileprovision"):
            data = _decode_profile(p)
            if not data:
                continue
            ents = data.get("Entitlements") or {}
            app = ents.get("application-identifier") or ents.get("com.apple.application-identifier") or ""
            if EXPECTED_APP not in str(app):
                continue
            best = (p, data, ents, p.stat().st_mtime)
            # prefer the newest matching profile
    if best is None:
        return {
            "teamId": None,
            "profileName": None,
            "expiresAt": None,
            "appId": EXPECTED_APP,
            "containerPresent": False,
            "entitlementsMatch": False,
            "missingEntitlements": sorted(expected_keys),
        }
    _, data, ents, _ = best
    team = None
    teams = data.get("TeamIdentifier") or ents.get("com.apple.developer.team-identifier")
    if isinstance(teams, list) and teams:
        team = teams[0]
    elif isinstance(teams, str):
        team = teams
    containers = ents.get("com.apple.developer.icloud-container-identifiers") or []
    if isinstance(containers, str):
        containers = [containers]
    missing = [k for k in expected_keys if k not in ents]
    # container must be present in the profile
    container_ok = EXPECTED_CONTAINER in containers
    exp = data.get("ExpirationDate")
    exp_iso = None
    if isinstance(exp, datetime):
        if exp.tzinfo is None:
            exp = exp.replace(tzinfo=timezone.utc)
        exp_iso = exp.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {
        "teamId": team,
        "profileName": data.get("Name"),
        "expiresAt": exp_iso,
        "appId": EXPECTED_APP,
        "containerPresent": container_ok,
        "entitlementsMatch": not missing and container_ok,
        "missingEntitlements": missing,
    }


def source_bundle():
    missing = [n for n in MODEL_REQUIRED if not (MODEL_BUNDLE / n).exists()]
    present = MODEL_BUNDLE.exists() and not missing
    model = MODEL_BUNDLE / "model.safetensors"
    size = model.stat().st_size if model.exists() else None
    # Fingerprint: sha256 of the small descriptors plus the weights size. Avoids hashing 968 MB on every run.
    h = hashlib.sha256()
    for name in ("config.json", "value_probe.json"):
        p = MODEL_BUNDLE / name
        if p.exists():
            h.update(p.read_bytes())
    h.update(f"model.safetensors:{size or 0}".encode())
    return {
        "bundlePresent": present,
        "missingFiles": missing,
        "modelBytes": size,
        "fingerprint": h.hexdigest()[:16],
        "expectedFingerprint": None,
        "loadMs": None,
        "loadError": None,
        "simulator": False,
    }


def bbsi():
    script = ROOT / "Tools" / "sync-bbsi.sh"
    if not script.exists():
        return {"inSync": False, "detail": "Tools/sync-bbsi.sh is missing."}
    code, out, err = run(["bash", str(script), "--check"], timeout=30)
    text = (out + err).strip()
    return {"inSync": code == 0, "detail": text or ("The copies match." if code == 0 else "The copies differ.")}


def test_run():
    live = ROOT / "TESTING" / "reports" / "live" / "feed.jsonl"
    running = live.exists() and (time.time() - live.stat().st_mtime) < 180
    run_id = None
    current = ROOT / "TESTING" / "reports" / "live" / "current"
    if current.exists():
        run_id = current.read_text().strip() or None
    pass_n = fail_n = pending_n = 0
    ended = None

    meta = ROOT / "TESTING" / "reports" / "latest-run" / "run.json"
    if meta.exists():
        try:
            data = json.loads(meta.read_text())
            run_id = run_id or data.get("runId") or data.get("run")
            pending_raw = data.get("pending") or ""
            if isinstance(pending_raw, str):
                pending_n = len([x for x in pending_raw.split(",") if x.strip()])
            elif isinstance(pending_raw, list):
                pending_n = len(pending_raw)
            ended = data.get("endedAt") or data.get("ended")
        except Exception:
            pass

    # While a run is going, tally finished tests from the live feed (type=test-end).
    if live.exists():
        try:
            for line in live.read_text().splitlines():
                if not line.strip():
                    continue
                ev = json.loads(line)
                if ev.get("type") == "test-end":
                    st = (ev.get("status") or ev.get("result") or "").lower()
                    if st == "fail" or st == "failed":
                        fail_n += 1
                    elif st == "pending":
                        pending_n = max(pending_n, pending_n)
                    else:
                        # pass, skipped-as-pending is already in run.json
                        if st in ("pass", "passed", "ok"):
                            pass_n += 1
        except Exception:
            pass

    latest = ROOT / "TESTING" / "reports" / "latest-run" / "report.json"
    if not latest.exists():
        latest = ROOT / "TESTING" / "reports" / "latest-run" / "report-phone.json"
    if latest.exists():
        try:
            data = json.loads(latest.read_text())
            run_id = run_id or data.get("runId") or data.get("run") or data.get("id")
            tally = data.get("tally") or {}
            if tally or "pass" in data:
                pass_n = int(tally.get("pass") or data.get("pass") or pass_n)
                fail_n = int(tally.get("fail") or data.get("fail") or fail_n)
                pending_n = int(tally.get("pending") or data.get("pending") or pending_n)
            ended = data.get("endedAt") or data.get("ended") or ended
        except Exception:
            pass
    return {
        "runId": run_id,
        "running": running,
        "pass": pass_n,
        "fail": fail_n,
        "pending": pending_n,
        "endedAt": ended,
    }


def main():
    facts = {
        "disk": disk(),
        "relay": relay(),
        "signing": signing(),
        "bbsi": bbsi(),
        "testRun": test_run(),
        "sourceBundle": source_bundle(),
    }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    dest = OUT_DIR / "latest.json"
    tmp = OUT_DIR / "latest.json.tmp"
    payload = {"at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "source": "collect.py", "facts": facts}
    tmp.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n")
    tmp.replace(dest)
    print(f"Wrote {dest}")
    d = facts["disk"]
    print(f"disk freeBytes={d['freeBytes']} runActive={d['runActive']}")
    r = facts["relay"]
    print(f"relay running={r['running']} 8737={r['listening8737']} 8738={r['listening8738']} older={r['binaryOlderThanSource']}")
    print(f"signing team={facts['signing']['teamId']} container={facts['signing']['containerPresent']}")
    print(f"bbsi inSync={facts['bbsi']['inSync']}")
    print(f"testrun {facts['testRun']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
