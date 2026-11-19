#!/usr/bin/env python3
"""Live run status + ETA for Inly Admin (Tests screen, Live Activity, finish notification).
Writes reports/live/status.json and <run>/status.json. Local files only, no network.

The ETA is an estimate: per-class times from earlier runs' traces (median), per-phase times from
earlier phase-times.txt when a class has no history, then scaled by this run's own pace so far.
usage: live_status.py OUT LIVE RUN_ID T0 ONLY CLASSES [--once]
"""
import datetime, glob, json, os, re, statistics, subprocess, sys, time, zoneinfo
OUT, LIVE, RUN, T0, ONLY, CLASSES = sys.argv[1:7]
ONCE = '--once' in sys.argv
T0 = float(T0)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPORTS = os.path.join(ROOT, 'reports')
ET = zoneinfo.ZoneInfo('America/New_York')
CLASS_OVERHEAD = 35.0   # fresh xcodebuild runner + app stop per class (measured ~30-40 s on this Mac)
TITLES = {'P0': 'Preflight and build', 'P1': 'Inly SI brain checks', 'P2': 'Every screen, tab and sheet',
          'P3': 'Inly SI conversation quality', 'P4': 'Review items, one by one', 'P5': 'Accessibility and appearance',
          'P6': 'Performance, memory and privacy', 'P7': 'Crash and regression'}

def plan():
    """[(phase, class)] in run order, parsed from run-rigorous.sh so it never drifts from the runner."""
    src = open(os.path.join(ROOT, 'run-rigorous.sh')).read()
    only = [p for p in ONLY.split(',') if p]
    cls = [c for c in CLASSES.split(',') if c]
    out = []
    for ph, lst in re.findall(r'uitest (P\d) "([^"$]+)"', src):
        if only and ph not in only: continue
        for c in lst.split(','):
            if c == 'Soak': continue
            if cls and c.split('/')[0] not in cls: continue
            out.append((ph, c))
    return out

def history():
    """Median seconds per class (and per test method) from earlier runs' traces."""
    per = {}
    for run in sorted(glob.glob(REPORTS + '/2*/')):
        if os.path.basename(run.rstrip('/')) == RUN: continue
        bucket = {}
        for t in glob.glob(run + 'steps/*/trace.json'):
            try:
                d = json.load(open(t)); a = d.get('startedAt'); b = d.get('finishedAt')
                s = (datetime.datetime.fromisoformat(b.replace('Z', '+00:00')) - datetime.datetime.fromisoformat(a.replace('Z', '+00:00'))).total_seconds()
            except Exception:
                continue
            tid = d.get('id', '')
            cls, _, meth = tid.partition('.')
            bucket[cls] = bucket.get(cls, 0) + s
            per.setdefault(cls + '/' + meth, []).append(s)
        for c, s in bucket.items(): per.setdefault(c, []).append(s)
    return {k: statistics.median(v) for k, v in per.items()}

def phase_history():
    per = {}
    for f in glob.glob(REPORTS + '/2*/phase-times.txt'):
        if RUN in f: continue
        for l in open(f):
            a = l.split()
            if len(a) == 2 and a[1].isdigit(): per.setdefault(a[0], []).append(int(a[1]))
    return {k: statistics.median(v) for k, v in per.items()}

def feed():
    rows = []
    try:
        for l in open(os.path.join(LIVE, 'feed.jsonl')):
            try:
                d = json.loads(l)
                if d.get('run') == RUN: rows.append(d)
            except Exception: pass
    except FileNotFoundError: pass
    return rows

def mem_free():
    try:
        o = subprocess.run(['memory_pressure', '-Q'], capture_output=True, text=True, timeout=10).stdout
        m = re.search(r'free percentage:\s*(\d+)%', o); return int(m.group(1)) if m else None
    except Exception: return None

def disk_free():
    st = os.statvfs('/'); return round(st.f_bavail * st.f_frsize / 1e9, 1)

def et(ts):
    return datetime.datetime.fromtimestamp(ts, ET)

def estimate(p, hist, phist):
    est = []
    for ph, c in p:
        if c in hist: s = hist[c]
        elif '/' in c and c.replace('/', '/', 1) in hist: s = hist[c]
        else:
            same = [x for x in p if x[0] == ph]
            s = (phist.get(ph, 600) / max(1, len(same))) - CLASS_OVERHEAD
        est.append(max(20.0, s) + CLASS_OVERHEAD)
    return est

def build():
    p = plan(); hist = history(); phist = phase_history(); ev = feed()
    est = estimate(p, hist, phist)
    phase = 'P0'; title = TITLES['P0']; current = ''; last_fail = ''; ended = False; started = {}
    counts = {'pass': 0, 'fail': 0, 'pending': 0}
    done_classes = set(); class_start = {}
    for d in ev:
        t = d.get('type')
        if t == 'phase': phase = d.get('phase', phase); title = d.get('title', TITLES.get(phase, ''))
        elif t == 'test-start':
            current = d.get('test', ''); c = current.split('.')[0]
            class_start.setdefault(c, d.get('at'))
        elif t == 'test-end':
            st = d.get('status', '')
            if st in counts: counts[st] += 1
            elif st: counts['pending'] += 1
        elif t == 'failure':
            last_fail = (d.get('test', '') + ': ' + (d.get('reason') or '')).strip(': ')[:160]
        elif t == 'run-end': ended = True
    # A class is done once a later class (or phase) has started.
    order = [c.split('/')[0] for _, c in p]
    seen = [c for c in class_start]
    for i, c in enumerate(seen[:-1]): done_classes.add(c)
    if ended: done_classes.update(seen)
    now = time.time(); elapsed = now - T0
    done_idx = [i for i, (_, c) in enumerate(p) if c.split('/')[0] in done_classes]
    # Pace: actual seconds for finished classes vs the history estimate for them.
    est_done = sum(est[i] for i in done_idx)
    first = min([datetime.datetime.fromisoformat(v.replace('Z', '+00:00')).timestamp() for v in class_start.values()] or [now])
    actual_done = (now - first) if done_idx else 0
    cur_idx = next((i for i, (_, c) in enumerate(p) if c.split('/')[0] not in done_classes), None)
    cur_spent = 0.0
    if cur_idx is not None:
        cs = class_start.get(p[cur_idx][1].split('/')[0])
        if cs:
            cur_spent = now - datetime.datetime.fromisoformat(cs.replace('Z', '+00:00')).timestamp()
            actual_done -= cur_spent
    pace = 1.0
    if est_done > 120 and actual_done > 60: pace = min(1.8, max(0.6, actual_done / est_done))
    remaining = 0.0
    if cur_idx is not None:
        remaining += max(est[cur_idx] * pace - cur_spent, 15)
        remaining += sum(est[i] for i in range(cur_idx + 1, len(p))) * pace
    if phase == 'P0' and not class_start: remaining += max(0, phist.get('P0', 300) - elapsed)
    total_classes = len(p); done_n = len(done_idx)
    progress = 1.0 if ended else (done_n / total_classes if total_classes else 0)
    low, high = remaining * 0.85, remaining * 1.25
    finish = now + remaining
    shot = ''
    shots = sorted(glob.glob(OUT + '/steps/*/*.png'), key=os.path.getmtime)
    fails = [s for s in shots if s.endswith('failure.png')]
    if fails: shot = fails[-1]
    elif shots: shot = shots[-1]
    return {
        'schemaVersion': 1, 'runId': RUN, 'updatedAt': et(now).isoformat(timespec='seconds'),
        'phase': phase, 'phaseTitle': title, 'currentTest': current, 'ended': ended,
        'counts': counts, 'classesDone': done_n, 'classesTotal': total_classes, 'progress': round(progress, 3),
        'elapsedSeconds': int(elapsed),
        'etaSeconds': 0 if ended else int(remaining), 'etaLowSeconds': 0 if ended else int(low), 'etaHighSeconds': 0 if ended else int(high),
        'finishAt': et(now if ended else finish).isoformat(timespec='seconds'),
        'finishText': et(now if ended else finish).strftime('%-I:%M %p ET'),
        'finishRangeText': '' if ended else (et(now + low).strftime('%-I:%M') + '–' + et(now + high).strftime('%-I:%M %p ET')),
        'pace': round(pace, 2),
        'estimateNote': 'Estimate. Based on how long these tests took in earlier runs, adjusted for this run\'s pace so far.',
        'memFreePct': mem_free(), 'diskFreeGB': disk_free(), 'lastFailure': last_fail,
        'thumbnail': shot,
    }

def write(s):
    for path in (os.path.join(LIVE, 'status.json'), os.path.join(OUT, 'status.json')):
        tmp = path + '.tmp'
        with open(tmp, 'w') as f: json.dump(s, f, indent=1)
        os.replace(tmp, path)

if __name__ == '__main__':
    while True:
        s = build(); write(s)
        if ONCE or s['ended']: break
        time.sleep(10)
