#!/bin/bash
# Cross-check vectors for the Swift verifier, signed by Inly Security's REAL sign_record.py using a THROWAWAY test
# keypair generated here, in a temp dir that is deleted at the end. No production private key is read or needed:
# this never touches Security's keys folder. Only the throwaway PUBLIC keys and the signed records are kept.
# Needs OpenSSL 3.5+ (ML-DSA) and python3. Output: Tools/CardSealVerify/vectors/crosscheck-vectors.json
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
SIGNER="${SIGN_RECORD:-/cursor/stores/store-cd907542-7b18-4c35-8c3b-e13f78d30d4c/security/card-seal/sign_record.py}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tool" "$T/keys"
cp "$SIGNER" "$T/tool/sign_record.py"          # a copy, so public/ output lands in the temp dir
openssl genpkey -algorithm ML-DSA-65 -out "$T/keys/card-seal-mldsa65.key.pem" 2>/dev/null
openssl genpkey -algorithm ED25519 -out "$T/keys/card-seal-ed25519.key.pem" 2>/dev/null
export INLY_SEAL_KEYS_DIR="$T/keys"
python3 "$T/tool/sign_record.py" export-public >/dev/null
T="$T" OUT="$here/vectors/crosscheck-vectors.json" python3 - <<'PY'
import json, os, subprocess, base64
T = os.environ["T"]; S = T + "/tool/sign_record.py"
pub = json.load(open(T + "/tool/public/keys.json"))
m = {k["algorithm"]: k["public_key_b64"] for k in pub["keys"]}
recs = [
  ("plain", {"card_id": "INLY-0001-0001", "issued": "12/06/2026", "seal_code": "K7Q2M9", "username": "ry"}),
  ("leap day", {"card_id": "INLY-0001-0002", "issued": "02/29/2028", "seal_code": "AB12CD34", "username": "leap_day"}),
  ("accents and CJK", {"card_id": "INLY-0001-0003", "issued": "01/31/2027", "seal_code": "ZZ99", "username": "José 日本語"}),
  ("quote and backslash", {"card_id": "INLY-0001-0004", "issued": "10/05/2026", "seal_code": "Q1W2E3R4", "username": "a\"b\\c"}),
  ("emoji", {"card_id": "INLY-0001-0005", "issued": "11/11/2026", "seal_code": "EMO1", "username": "red \U0001F534 dot"}),
]
out = []
for name, rec in recs:
    p = T + "/rec.json"; q = T + "/rec.signed.json"
    json.dump(rec, open(p, "w"), ensure_ascii=False)
    subprocess.run(["python3", S, "sign", p, q], check=True, capture_output=True)
    out.append({"name": name, "signed": json.load(open(q))})
    r = subprocess.run(["python3", S, "verify", q], capture_output=True, text=True)
    assert r.stdout.startswith("VALID"), name   # Security's own verifier agrees before Swift sees it
doc = {"note": "THROWAWAY test keys only; regenerate with Tools/CardSealVerify/make-vectors.sh",
       "key_id": pub["key_id"], "ed25519": m["Ed25519"], "mldsa65": m["ML-DSA-65"], "vectors": out}
os.makedirs(os.path.dirname(os.environ["OUT"]), exist_ok=True)
json.dump(doc, open(os.environ["OUT"], "w"), indent=1, ensure_ascii=False); open(os.environ["OUT"], "a").write("\n")
print("vectors:", len(out))
PY
