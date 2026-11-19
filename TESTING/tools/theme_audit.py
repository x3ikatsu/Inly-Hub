#!/usr/bin/env python3
"""Theme-consistency audit (big-push item pub-theme-checks, Ry 18 Nov 2026: "one coherent system", "animations too").

Scans the SwiftUI sources of both apps (InlyHub is compiled into Inly Admin too) for things that bypass the shared
theme in InlyHub/Hub/Theme.swift: ad-hoc animation curves, hard-coded colors, raw system fonts, spinners that are
not the shared loader, and one-off corner radii. Writes reports/theme/latest.json (+ .txt).

Ratchet: spots already in the code are listed in theme-baseline.json as known and reported for Ry's approval
(no unapproved design change). Any spot NOT in the baseline fails (exit 1). --update-baseline rewrites it.
Nothing here is estimated: every number is a count of real source lines.
"""
import json, os, re, sys, hashlib, datetime

IOS = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ROOTS = ["InlyHub", "InlyAdmin/InlyAdmin", "Hub/BBSI/Sources"]
SKIP_DIRS = ("/Tests", "/build/", "/OnDeviceModel/", "Tests/")
THEME_FILES = {"InlyHub/Hub/Theme.swift", "InlyHub/Hub/Marks.swift"}
# Palette/shader/renderer files define the theme's own color math; they are the source, not consumers.
PALETTE_FILES = re.compile(r"(Palette|Shaders?|Metal|RenderCore|Sky|LivingArt|Params|FieldMetal|Season)\w*\.swift$")
BASELINE = os.path.join(IOS, "TESTING", "theme-baseline.json")
OUT = os.path.join(IOS, "TESTING", "reports", "theme")

ANIM = re.compile(r"(withAnimation\s*\(|\.animation\s*\(|Animation\s*\.|\banimation:\s*)\s*\.?(spring|easeOut|easeIn|easeInOut|linear|interactiveSpring|timingCurve|smooth|snappy|bouncy)\b")
ANIM_DEFAULT = re.compile(r"withAnimation\s*\{|withAnimation\s*\(\s*\)|\.animation\s*\(\s*\.default")
COLOR = re.compile(r"\b(Color|UIColor)\s*\(\s*(red:|\.sRGB|hue:|white:|hex:)")
FONT = re.compile(r"\.font\s*\(\s*\.system\s*\(")
SPINNER = re.compile(r"\bProgressView\s*\(\s*\)")
RADIUS = re.compile(r"cornerRadius:\s*([0-9]+(?:\.[0-9]+)?)")
THEME_RADII = {10, 12, 14, 15, 16, 18, 20, 22, 24, 28}  # HubRadius scale

RULES = {
    "adhoc-animation": "animation curve written inline instead of a HubMotion token",
    "default-animation": "withAnimation with no curve (system default, not the theme's)",
    "hardcoded-color": "Color(red:/hue:/white:) outside the theme palette",
    "system-font": ".font(.system(...)) instead of Font.inly",
    "adhoc-spinner": "bare ProgressView() instead of HubLoading",
    "offscale-radius": "corner radius not on the theme's radius scale",
}

def files():
    for r in ROOTS:
        for d, _, fs in os.walk(os.path.join(IOS, r)):
            rel_d = os.path.relpath(d, IOS)
            if any(s in rel_d + "/" for s in SKIP_DIRS):
                continue
            for f in fs:
                if f.endswith(".swift"):
                    yield os.path.join(rel_d, f)

def scan():
    spots = []
    seen_text = {}
    for rel in sorted(files()):
        if rel in THEME_FILES:
            continue
        try:
            lines = open(os.path.join(IOS, rel), encoding="utf-8").read().split("\n")
        except Exception:
            continue
        # BBSI package and its synced copy in the app are the same source; count once.
        key = os.path.basename(rel) if "/BBSI/" in rel else rel
        body = "\n".join(lines)
        if key in seen_text and seen_text[key] == body:
            continue
        seen_text[key] = body
        palette = bool(PALETTE_FILES.search(rel))
        for i, ln in enumerate(lines, 1):
            code = ln.split("//")[0]
            if not code.strip():
                continue
            hits = []
            if ANIM.search(code) and "HubMotion" not in code and "HubTheme." not in code:
                hits.append("adhoc-animation")
            if ANIM_DEFAULT.search(code):
                hits.append("default-animation")
            if COLOR.search(code) and not palette:
                hits.append("hardcoded-color")
            if FONT.search(code):
                hits.append("system-font")
            if SPINNER.search(code):
                hits.append("adhoc-spinner")
            for m in RADIUS.finditer(code):
                v = float(m.group(1))
                if v not in THEME_RADII and v > 4:
                    hits.append("offscale-radius")
            for h in hits:
                snippet = code.strip()[:140]
                sid = hashlib.sha1(f"{h}|{rel}|{snippet}".encode()).hexdigest()[:12]
                spots.append({"id": sid, "rule": h, "file": rel, "line": i, "code": snippet,
                              "app": "Admin" if rel.startswith("InlyAdmin") else "Both (shared)"})
    return spots

def main():
    spots = scan()
    base = set()
    if os.path.exists(BASELINE):
        base = set(json.load(open(BASELINE)).get("known", []))
    if "--update-baseline" in sys.argv:
        json.dump({"note": "Known off-theme spots, reported to Ry for approval 18 Nov 2026. New spots fail.",
                   "known": sorted({s["id"] for s in spots})}, open(BASELINE, "w"), indent=1)
        base = {s["id"] for s in spots}
    for s in spots:
        s["new"] = s["id"] not in base
    counts = {r: sum(1 for s in spots if s["rule"] == r) for r in RULES}
    new = [s for s in spots if s["new"]]
    byfile = {}
    for s in spots:
        byfile.setdefault(s["file"], 0)
        byfile[s["file"]] += 1
    rep = {"schemaVersion": 1, "kind": "theme-audit",
           "generatedAt": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
           "rules": RULES, "counts": counts, "total": len(spots), "newCount": len(new),
           "topFiles": sorted(byfile.items(), key=lambda kv: -kv[1])[:15],
           "new": new, "spots": spots, "pass": len(new) == 0}
    os.makedirs(OUT, exist_ok=True)
    json.dump(rep, open(os.path.join(OUT, "latest.json"), "w"), indent=1)
    with open(os.path.join(OUT, "latest.txt"), "w") as t:
        t.write(f"Theme audit {rep['generatedAt']}: {len(spots)} off-theme spots, {len(new)} new\n")
        for r, c in counts.items():
            t.write(f"  {r:18} {c:4}  {RULES[r]}\n")
        t.write("Top files:\n")
        for f, c in rep["topFiles"]:
            t.write(f"  {c:4}  {f}\n")
        for s in new:
            t.write(f"NEW {s['rule']} {s['file']}:{s['line']}  {s['code']}\n")
    print(open(os.path.join(OUT, "latest.txt")).read())
    sys.exit(0 if rep["pass"] else 1)

if __name__ == "__main__":
    main()
