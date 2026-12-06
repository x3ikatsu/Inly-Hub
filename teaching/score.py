#!/usr/bin/env python3
"""Rebuilds scorecard.json from mac-inly-admin-network.jsonl. Ry (Nov 18, 2026): "it needs a 86% average to pass,
always, no excuses". Strict: average >= 0.86, no rounding, no dropped cases. A case where the student was
unavailable scores 0. Contaminated cases are kept and listed but not scored (they never count as blind)."""
import json, sys, datetime
from fractions import Fraction
PASS_THRESHOLD = 0.86

def case_score(c):
    if c.get("contaminated"): return None
    if not c.get("student_blind_answer") or c.get("student_unavailable"): return 0.0
    s = c.get("score", {})
    return float(s.get("total", 0.0)) / float(s.get("max", 1) or 1)

def verdict(scores):
    """scores: list of floats (unscored cases excluded by caller). Exact compare, no rounding."""
    if not scores: return None, "FAIL"  # no scored cases is never a pass
    total = sum(Fraction(str(x)) for x in scores)
    avg = total / len(scores)
    return float(avg), ("PASS" if avg >= Fraction(str(PASS_THRESHOLD)) else "FAIL")

def build(lines):
    cases = [json.loads(l) for l in lines if l.strip()]
    scored = [(c, case_score(c)) for c in cases]
    vals = [s for _, s in scored if s is not None]
    avg, status = verdict(vals)
    lessons = {"proposed": 0, "accepted": 0, "rejected": 0}
    for c in cases:
        st = c.get("lesson_status")
        if st in lessons: lessons[st] += 1
    return {"format": 2, "area": "Mac - Inly Admin Network",
            "updated": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
            "pass_threshold": PASS_THRESHOLD, "average": avg, "status": status,
            "rule": "PASS only if average >= 0.86 exactly (no rounding, no dropped cases; student unavailable = 0)",
            "cases": len(cases), "scored_cases": len(vals),
            "blind_cases": sum(1 for c in cases if c.get("blind") and not c.get("contaminated")),
            "contaminated_cases": sum(1 for c in cases if c.get("contaminated")),
            "lessons": lessons,
            "history": [{"case_id": c.get("case_id"), "ts": c.get("ts"), "score": s,
                         "blind": bool(c.get("blind")) and not c.get("contaminated"),
                         "contaminated": bool(c.get("contaminated"))} for c, s in scored],
            "note": "Scores come from blind quizzes of a local model. Nothing is trained from these logs yet."}

if __name__ == "__main__":
    import os
    d = os.path.dirname(os.path.abspath(__file__))
    sc = build(open(os.path.join(d, "mac-inly-admin-network.jsonl")).readlines())
    json.dump(sc, open(os.path.join(d, "scorecard.json"), "w"), indent=2)
    print(sc["status"], sc["average"])
