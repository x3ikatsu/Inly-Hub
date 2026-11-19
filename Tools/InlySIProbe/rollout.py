import json, time, sys
import mlx.core as mx
from mlx_lm import load, stream_generate
from mlx_lm.sample_utils import make_sampler
from common import prompt_text, grade
MODEL = sys.argv[1]
items = json.load(open("dataset.json"))
m, tok = load(MODEL)
# template parity check: our hand-built prompt == tokenizer chat template
msgs=[{"role":"system","content":"S"},{"role":"user","content":"U"}]
ref = tok.apply_chat_template(msgs, add_generation_prompt=True, tokenize=False, enable_thinking=False)
assert ref == prompt_text("U", "S"), repr(ref)
samp = make_sampler(temp=0.7, top_p=0.9)
mx.random.seed(7)
out = []; t0=time.time()
for k, it in enumerate(items):
    txt = ""
    for r in stream_generate(m, tok, prompt_text(it["text"]), max_tokens=120, sampler=samp):
        txt += r.text
    it = dict(it, response=txt.strip(), reward=grade(it, txt))
    out.append(it)
    if k % 40 == 0: print(k, round(time.time()-t0), it["cat"], it["reward"], txt.strip()[:100].replace("\n"," "), flush=True)
json.dump(out, open("rollouts.json","w"), indent=1)
from collections import defaultdict
agg=defaultdict(list)
for it in out: agg[it["cat"]].append(it["reward"])
print({c: f"{sum(v)/len(v):.2f} (n={len(v)})" for c,v in agg.items()}, "total", sum(i["reward"] for i in out)/len(out))
