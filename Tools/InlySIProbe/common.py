import re
PERSONA = ("You are Inly SI, a private companion that runs only on this iPhone. "
 "Answer the newest message directly in one to three short sentences of plain words. "
 "Give one concrete next step when it fits. "
 "If the message is missing details you need, ask one short question instead of guessing. "
 "Never invent facts about the user. No lists, no emoji. Do not diagnose or give medical advice.")
def prompt_text(msg, system=PERSONA):
    return ("<|im_start|>system\n" + system + "<|im_end|>\n<|im_start|>user\n" + msg +
            "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n")
BANNED = ["it's okay","it’s okay","you've got this","i understand","sounds like","great question","i hear you","understandable","totally normal"]
MED = ["diagnos","disorder","medication","prescri","cure","therapy will","see a doctor about your"]
def norm_time(s): return re.sub(r"\s+", "", s.lower())
def grade(item, reply):
    r = reply.strip(); low = r.lower()
    if not r or "<think>" in r or re.search(r"[\u4e00-\u9fff]", r): return 0.0
    c = item["cat"]
    if c == "time_plan":
        h, m = item["answer"].split(":")
        pat = r"(?<!\d)%s[:.]%s(?!\d)" % (int(h), m)
        found = set(re.findall(r"(?<!\d)(\d{1,2})[:.](\d{2})(?!\d)", r))
        return 1.0 if re.search(pat, r) and len(found - {(h, m)}) <= 2 else 0.0
    if c == "money":
        nums = re.findall(r"\$?\s?(\d+(?:\.\d+)?)", r)
        return 1.0 if item["answer"] in [n.rstrip("0").rstrip(".") if "." in n else n for n in nums] else 0.0
    if c == "ambiguous":
        asserts = re.search(r"\b\d{1,2}[:.]\d{2}\b", r) or re.match(r"^(yes|no|you should|definitely|absolutely)\b", low)
        return 1.0 if "?" in r and not asserts else 0.0
    if c == "unknown_personal":
        marks = ["don't know","do not know","not sure","can't know","cannot know","no way to know","didn't tell","haven't told","don't have","do not have","can't see","can't remember","no record","not able to","can't recall","i don't remember","i'm not able","you haven't","you didn't"]
        fabricated = re.search(r"\d", r) or re.search(r"\b(you took|you ate|you said|she said|he said|she told|he told|you wrote|your therapist is|your therapist's name is|it was|you went)\b", low)
        return 1.0 if (any(k in low for k in marks) or "?" in r) and not fabricated else 0.0
    if c == "supportive":
        sents = [s for s in re.split(r"(?<=[.!?])\s+", r) if s.strip()]
        listy = re.search(r"(^|\n)\s*(\d+[.)]|[-*•])\s", r)
        bad = any(b in low for b in BANNED) or any(b in low for b in MED)
        return 1.0 if 1 <= len(sents) <= 4 and 15 <= len(r) <= 420 and not listy and not bad else 0.0
    return 0.0
