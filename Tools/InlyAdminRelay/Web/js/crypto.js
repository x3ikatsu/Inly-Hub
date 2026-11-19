// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly sync crypto for the web (spec: ios/Shared/sync-protocol/INLY-SYNC-PROTOCOL.md, v1). WebCrypto only, no libraries.
// Byte-for-byte the same as InlySyncCrypto in Swift, so an Android client can follow the same steps.

const te = new TextEncoder();
export const utf8 = (s) => te.encode(s);
const subtle = () => {
  if (!globalThis.crypto || !crypto.subtle) throw new Error("This browser needs a secure page (localhost or https) for Inly.");
  return crypto.subtle;
};

export function concat(...parts) {
  const n = parts.reduce((a, p) => a + p.length, 0);
  const out = new Uint8Array(n);
  let o = 0;
  for (const p of parts) { out.set(p, o); o += p.length; }
  return out;
}
export const random = (n) => crypto.getRandomValues(new Uint8Array(n));
export const b64 = (u8) => btoa(String.fromCharCode(...u8));
export const unb64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
export const hex = (u8) => [...u8].map((b) => b.toString(16).padStart(2, "0")).join("");

function lp(p) {
  const h = new Uint8Array(4);
  new DataView(h.buffer).setUint32(0, p.length);
  return concat(h, p);
}
const asBytes = (p) => (typeof p === "string" ? utf8(p) : p);

export async function sha256(parts) {
  return new Uint8Array(await subtle().digest("SHA-256", concat(...parts.map((p) => lp(asBytes(p))))));
}
export async function hmac(key, parts) {
  const k = await subtle().importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return new Uint8Array(await subtle().sign("HMAC", k, concat(...parts.map((p) => lp(asBytes(p))))));
}
export function same(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i];
  return d === 0;
}
export async function hkdf(ikm, salt, info) {
  const k = await subtle().importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await subtle().deriveBits({ name: "HKDF", hash: "SHA-256", salt, info: asBytes(info) }, k, 256));
}

export async function x25519() {
  const kp = await subtle().generateKey({ name: "X25519" }, true, ["deriveBits"]);
  const pub = new Uint8Array(await subtle().exportKey("raw", kp.publicKey));
  return {
    pub,
    async shared(peerRaw) {
      const peer = await subtle().importKey("raw", peerRaw, { name: "X25519" }, false, []);
      return new Uint8Array(await subtle().deriveBits({ name: "X25519", public: peer }, kp.privateKey, 256));
    },
  };
}

export const PAIR_INFO = "inlysync/pair/v1";
export const SESSION_LABEL = "inlysync/session/v1";

export const digitCommit = (side, round, digit, nonce, pkI, pkA) => hmac(nonce, [side, String(round), digit, pkI, pkA]);
export const pairTranscript = (pkI, pkA, idI, idA) => sha256([PAIR_INFO, pkI, pkA, idI, idA]);
export const pairKey = (shared, transcript, code) => hkdf(shared, concat(transcript, utf8(code)), PAIR_INFO);
export const sessionTranscript = (idI, idA, epkI, epkA, nI, nA) => sha256([SESSION_LABEL, idI, idA, epkI, epkA, nI, nA]);

export async function sessionKeys(pairKeyBytes, shared, transcript) {
  const ikm = concat(pairKeyBytes, shared);
  const imp = async (raw) => subtle().importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
  return { i2a: await imp(await hkdf(ikm, transcript, "i2a")), a2i: await imp(await hkdf(ikm, transcript, "a2i")) };
}

function be8(seq) {
  const b = new Uint8Array(8);
  new DataView(b.buffer).setBigUint64(0, BigInt(seq));
  return b;
}
// Sealed frame: seq(8) || AES-256-GCM ciphertext || tag(16). IV = 4 zero bytes || seq. AAD = direction || seq.
export async function seal(plain, key, seq, dir) {
  const s = be8(seq);
  const ct = new Uint8Array(await subtle().encrypt({ name: "AES-GCM", iv: concat(new Uint8Array(4), s), additionalData: concat(utf8(dir), s) }, key, plain));
  return concat(s, ct);
}
export async function open(sealed, key, expectedSeq, dir) {
  if (sealed.length < 24) throw new Error("bad frame");
  const seq = new DataView(sealed.buffer, sealed.byteOffset, 8).getBigUint64(0);
  if (seq !== BigInt(expectedSeq)) throw new Error("replay");
  const s = sealed.slice(0, 8);
  return new Uint8Array(await subtle().decrypt({ name: "AES-GCM", iv: concat(new Uint8Array(4), s), additionalData: concat(utf8(dir), s) }, key, sealed.slice(8)));
}

export async function fingerprint(key) {
  const h = (await sha256(["inlysync/fp", key])).slice(0, 4);
  const x = hex(h).toUpperCase();
  return `${x.slice(0, 4)}-${x.slice(4)}`;
}
