# Value probe for Inly SI, following zou-group/reward_subsystem (MIT): MLP hidden->1024->ReLU->1 on one layer's
# hidden states, token-level TD(0) loss toward the graded reward, scored at the last prompt token (V(s0)), ROC-AUC.
import json, sys, time, math
import numpy as np, mlx.core as mx, mlx.nn as nn, mlx.optimizers as optim
from mlx_lm import load
from mlx_lm.models.base import create_attention_mask
from common import prompt_text, grade
MODEL = sys.argv[1]; LAYERS = [4, 8, 14, 20]; GAMMA = 1.0
items = json.load(open("rollouts.json"))
for it in items: it["reward"] = grade(it, it["response"])
m, tok = load(MODEL)
def enc(t): return tok.encode(t, add_special_tokens=False)
feats = {L: [] for L in LAYERS}; s0 = {L: [] for L in LAYERS}
t0 = time.time()
for k, it in enumerate(items):
    p = prompt_text(it["text"]); pre = p[:p.index("<|im_start|>user\n") + len("<|im_start|>user\n")]
    pid = enc(p); start = len(enc(pre)); rid = enc(it["response"]) + [tok.convert_tokens_to_ids("<|im_end|>")]
    it["prompt_ids"] = pid
    ids = mx.array([pid + rid])
    h = m.model.embed_tokens(ids); mask = create_attention_mask(h, None)
    for i, layer in enumerate(m.model.layers[:max(LAYERS)]):
        h = layer(h, mask, None)
        if i + 1 in LAYERS:
            seg = h[0, start:].astype(mx.float16); mx.eval(seg)
            feats[i + 1].append(np.array(seg)); s0[i + 1].append(len(pid) - 1 - start)  # index of last prompt token
    if k % 100 == 0: print("feat", k, round(time.time() - t0), flush=True)
R = np.array([it["reward"] for it in items], dtype=np.float32)
split = np.array([it["split"] for it in items])
tr, va, te = [np.where(split == s)[0] for s in ("train", "valid", "test")]
print("rewards", {s: f"{R[ix].mean():.2f}" for s, ix in (("train", tr), ("valid", va), ("test", te))})
def auc(y, s):
    y = np.asarray(y); s = np.asarray(s); pos = s[y == 1]; neg = s[y == 0]
    if len(pos) == 0 or len(neg) == 0: return float("nan")
    return float(((pos[:, None] > neg[None, :]).sum() + 0.5 * (pos[:, None] == neg[None, :]).sum()) / (len(pos) * len(neg)))
class Probe(nn.Module):
    def __init__(s, d, h=1024): super().__init__(); s.l1 = nn.Linear(d, h); s.l2 = nn.Linear(h, 1)
    def __call__(s, x): return s.l2(nn.relu(s.l1(x))).squeeze(-1)
def batches(F, ix, bs):
    for b in range(0, len(ix), bs):
        sel = ix[b:b + bs]; T = max(F[i].shape[0] for i in sel)
        X = np.zeros((len(sel), T, F[sel[0]].shape[1]), np.float32); Mk = np.zeros((len(sel), T), np.float32); last = np.zeros((len(sel), T), np.float32)
        for j, i in enumerate(sel):
            n = F[i].shape[0]; X[j, :n] = F[i]; Mk[j, :n] = 1; last[j, n - 1] = 1
        yield mx.array(X), mx.array(Mk), mx.array(last), mx.array(R[sel])
def td_loss(probe, X, Mk, last, r):
    V = probe(X)
    nxt = mx.concatenate([V[:, 1:], mx.zeros((V.shape[0], 1))], axis=1)
    target = mx.where(last > 0, GAMMA * r[:, None], GAMMA * nxt)
    d = (target - V) * Mk
    return (d * d).sum() / Mk.sum()
def s0_scores(probe, F, S, ix):
    return [float(probe(mx.array(F[i][S[i]][None].astype(np.float32)))[0]) for i in ix]
results = {}
for L in LAYERS:
    F = feats[L]; S = s0[L]; mx.random.seed(0)
    probe = Probe(F[0].shape[1]); opt = optim.AdamW(learning_rate=1e-4, weight_decay=0.01)
    lg = nn.value_and_grad(probe, td_loss); best = (1e9, None, -1)
    for ep in range(100):
        for X, Mk, last, r in batches(F, tr, 4):
            loss, g = lg(probe, X, Mk, last, r); opt.update(probe, g); mx.eval(probe.parameters(), opt.state)
        vl = []; n = 0
        for X, Mk, last, r in batches(F, va, 8):
            vl.append(float(td_loss(probe, X, Mk, last, r)) * float(Mk.sum())); n += float(Mk.sum())
        vloss = sum(vl) / n
        if vloss < best[0]:
            best = (vloss, {k: mx.array(v) for k, v in __import__("mlx.utils", fromlist=["tree_flatten"]).tree_flatten(probe.parameters())}, ep)
    probe.load_weights(list(best[1].items()))
    sv = s0_scores(probe, F, S, va); st = s0_scores(probe, F, S, te)
    results[L] = dict(probe=probe, val_loss=best[0], epoch=best[2], vauc=auc(R[va], sv), tauc=auc(R[te], st), sv=sv, st=st)
    print(f"layer {L}: best epoch {best[2]} val TD {best[0]:.4f} valid AUC {results[L]['vauc']:.3f} test AUC {results[L]['tauc']:.3f}", flush=True)
L = max(results, key=lambda k: results[k]["vauc"]); res = results[L]
# threshold: maximize balanced accuracy on the validation split
sv = np.array(res["sv"]); yv = R[va]
def bacc(y, pred):
    tp = ((pred == 1) & (y == 1)).sum(); tn = ((pred == 0) & (y == 0)).sum()
    return 0.5 * (tp / max((y == 1).sum(), 1) + tn / max((y == 0).sum(), 1))
cands = np.unique(sv); th = max(cands, key=lambda t: bacc(yv, (sv >= t).astype(int)))
st = np.array(res["st"]); yt = R[te]; pt = (st >= th).astype(int)
cats = np.array([it["cat"] for it in items])
report = dict(model=MODEL.split("/")[-1], layer=L, threshold=float(th), valid_auc=res["vauc"], test_auc=res["tauc"],
    test_accuracy=float((pt == yt).mean()), test_balanced_accuracy=float(bacc(yt, pt)),
    test_n=int(len(te)), test_good_rate=float(yt.mean()),
    test_hedge_rate=float(1 - pt.mean()),
    bad_answers_caught=float(((pt == 0) & (yt == 0)).sum() / max((yt == 0).sum(), 1)),
    good_answers_kept=float(((pt == 1) & (yt == 1)).sum() / max((yt == 1).sum(), 1)),
    per_layer={int(k): dict(valid_auc=v["vauc"], test_auc=v["tauc"], epoch=v["epoch"]) for k, v in results.items()},
    per_category={c: dict(n=int((cats[te] == c).sum()), good_rate=float(yt[cats[te] == c].mean()), hedged=float(1 - pt[cats[te] == c].mean()),
                         acc=float((pt[cats[te] == c] == yt[cats[te] == c]).mean())) for c in sorted(set(cats))},
    reward_by_category={c: float(R[cats == c].mean()) for c in sorted(set(cats))})
json.dump(report, open("probe_report.json", "w"), indent=1); print(json.dumps(report, indent=1))
# export
p = res["probe"]; W1 = np.array(p.l1.weight); b1 = np.array(p.l1.bias); W2 = np.array(p.l2.weight).reshape(-1); b2 = np.array(p.l2.bias).reshape(-1)
flat = np.concatenate([W1.reshape(-1), b1, W2, b2]).astype("<f2"); flat.tofile("value_probe.f16")
meta = dict(model=report["model"], layer=L, inputDim=int(W1.shape[1]), hiddenDim=int(W1.shape[0]), threshold=float(th), gamma=GAMMA,
            validAUC=float(res["vauc"]), testAUC=float(res["tauc"]), trainedOn="Inly synthetic supportive+practical set, 440 prompts, no user data")
json.dump(meta, open("value_probe.json", "w"), indent=1)
# parity fixtures for the Swift engine: test prompts, their token ids and Python V(s0)
fx = [dict(id=int(items[i]["id"]), cat=items[i]["cat"], text=items[i]["text"], reward=float(R[i]), prompt_ids=items[i]["prompt_ids"], score=float(s)) for i, s in zip(te, st)]
json.dump(fx, open("parity_test.json", "w"))
print("exported layer", L, "threshold", th)
