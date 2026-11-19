// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Pairing and sessions over the Mac's local web socket. Every WebSocket message is one sync frame (JSON before the
// handshake, sealed AES-GCM after). Mirrors SyncPairInitiator / SyncSessionInitiator in Swift.

import * as C from "./crypto.js";

const VERSION = 1;
const td = new TextDecoder();
const enc = (o) => C.utf8(JSON.stringify(o));
const dec = (u8) => JSON.parse(td.decode(u8));
// Swift encodes Data as base64 strings.
const B = (u8) => C.b64(u8);
const U = (s) => C.unb64(s);

export function socketURL() {
  const proto = location.protocol === "https:" ? "wss:" : "ws:";
  return `${proto}//${location.host}/sync`;
}

function openSocket() {
  return new Promise((res, rej) => {
    const ws = new WebSocket(socketURL());
    ws.binaryType = "arraybuffer";
    const queue = [], waiters = [];
    ws.onmessage = (ev) => {
      const u8 = new Uint8Array(ev.data);
      const w = waiters.shift();
      if (w) w.res(u8); else queue.push(u8);
    };
    ws.onclose = () => { while (waiters.length) waiters.shift().rej(new Error("closed")); ws.closedFlag = true; ws.onclosed?.(); };
    ws.onerror = () => rej(new Error("Can't reach the Mac. Is the Inly relay running?"));
    ws.onopen = () => res({
      ws,
      send: (u8) => ws.send(u8),
      next: (ms = 15000) => new Promise((r, j) => {
        if (queue.length) return r(queue.shift());
        if (ws.closedFlag) return j(new Error("closed"));
        const t = setTimeout(() => j(new Error("The Mac stopped answering.")), ms);
        waiters.push({ res: (v) => { clearTimeout(t); r(v); }, rej: (e) => { clearTimeout(t); j(e); } });
      }),
      close: () => ws.close(),
    });
  });
}

/** Types the 6-digit code shown in Inly Admin (or by `inlyadmin-relay web-pair`). Returns the peer record. */
export async function pair(me, code) {
  const digits = (code.match(/\d/g) || []).join("");
  if (digits.length !== 6) throw new Error("Codes are six digits.");
  const sock = await openSocket();
  try {
    const eph = await C.x25519();
    sock.send(enc({ t: "pair1", v: VERSION, id: me.id, name: me.name, kind: "web", pk: B(eph.pub) }));
    let f = dec(await sock.next());
    if (f.t === "fail") throw new Error(f.reason || "Pairing isn't open. Get a new code.");
    if (f.t !== "pair2" || !f.id || !f.pk) throw new Error("Unexpected answer from the Mac.");
    const peer = { id: f.id, name: f.name || "Mac", kind: f.kind || "mac" };
    const pkA = U(f.pk);
    for (let round = 0; round < 6; round++) {
      const nonce = C.random(16);
      sock.send(enc({ t: "pc", v: VERSION, round, value: B(await C.digitCommit("i", round, digits[round], nonce, eph.pub, pkA)) }));
      f = dec(await sock.next());
      if (f.t === "fail") throw new Error(f.reason || "Wrong code.");
      if (f.t !== "pc" || f.round !== round) throw new Error("Pairing got out of step.");
      const theirCommit = U(f.value);
      sock.send(enc({ t: "pn", v: VERSION, round, value: B(nonce) }));
      f = dec(await sock.next());
      if (f.t === "fail") throw new Error(f.reason || "Wrong code. Get a new code and try again.");
      const expect = await C.digitCommit("a", round, digits[round], U(f.value), eph.pub, pkA);
      if (!C.same(expect, theirCommit)) throw new Error("Wrong code. Get a new code and try again.");
    }
    const shared = await eph.shared(pkA);
    const T = await C.pairTranscript(eph.pub, pkA, me.id, peer.id);
    const key = await C.pairKey(shared, T, digits);
    sock.send(enc({ t: "pok", v: VERSION, value: B(await C.hmac(key, ["i-ok", T])) }));
    f = dec(await sock.next());
    if (f.t !== "pok" || !C.same(U(f.value), await C.hmac(key, ["a-ok", T]))) throw new Error("The Mac couldn't confirm the pairing.");
    return { ...peer, key: C.b64(key), pairedAt: Date.now(), fingerprint: await C.fingerprint(key) };
  } finally {
    sock.close();
  }
}

/** A sealed session with the Mac. onMessage gets every SyncMessage after the handshake. */
export async function connect(me, peer, onMessage, onClose) {
  const sock = await openSocket();
  const key = C.unb64(peer.key);
  const eph = await C.x25519();
  const nI = C.random(32);
  sock.send(enc({ t: "hello", v: VERSION, id: me.id, pk: B(eph.pub), nonce: B(nI), ts: Date.now() / 1000 }));
  const f = dec(await sock.next());
  if (f.t === "fail") throw new Error(f.reason || "This browser isn't paired any more.");
  if (f.t !== "hello2" || f.id !== peer.id) throw new Error("That isn't your Mac.");
  const epkA = U(f.pk), nA = U(f.nonce);
  const T = await C.sessionTranscript(me.id, peer.id, eph.pub, epkA, nI, nA);
  if (!C.same(U(f.value), await C.hmac(key, ["a-ok", T]))) throw new Error("That isn't your Mac.");
  const keys = await C.sessionKeys(key, await eph.shared(epkA), T);
  let sendSeq = 0, recvSeq = 0, chain = Promise.resolve();
  const session = {
    send(msg) {
      const plain = enc({ v: VERSION, ...msg });
      const seq = sendSeq++;
      chain = chain.then(async () => sock.send(await C.seal(plain, keys.i2a, seq, "i2a")));
      return chain;
    },
    close: () => sock.close(),
  };
  sock.ws.onclosed = () => onClose?.();
  (async () => {
    try {
      for (;;) {
        const sealed = await sock.next(120000).catch((e) => { if (sock.ws.closedFlag) throw e; return null; });
        if (!sealed) continue;
        const m = dec(await C.open(sealed, keys.a2i, recvSeq++, "a2i"));
        onMessage(m);
      }
    } catch { sock.close(); }
  })();
  return session;
}
