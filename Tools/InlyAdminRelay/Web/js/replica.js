// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The synced app state on this browser: last writer wins per field, hybrid logical clock. Mirrors SyncReplica in Swift.

const PREFIXES = ["nav.", "si.", "bb.", "rr.", "goals.", "device."];
const MAX_VALUE = 512 * 1024;
export function validKey(k) {
  return typeof k === "string" && k.length > 0 && k.length <= 160 && PREFIXES.some((p) => k.startsWith(p)) && /^[A-Za-z0-9._:-]+$/.test(k);
}
const validId = (s) => typeof s === "string" && s.length > 0 && s.length <= 80 && /^[A-Za-z0-9_-]+$/.test(s);
export const less = (a, b) => (a.ms !== b.ms ? a.ms < b.ms : a.c !== b.c ? a.c < b.c : a.d < b.d);

export class Replica {
  constructor(deviceId, saved) {
    this.deviceId = deviceId;
    this.last = saved?.last ?? { ms: 0, c: 0, d: deviceId };
    this.seq = saved?.seq ?? 0;
    this.entries = saved?.entries ?? {};
    this.vector = saved?.vector ?? {};
  }
  toJSON() { return { deviceId: this.deviceId, last: this.last, seq: this.seq, entries: this.entries, vector: this.vector }; }
  value(k) { return this.entries[k]?.v ?? null; }
  json(k) { try { const v = this.value(k); return v == null ? null : JSON.parse(v); } catch { return null; } }
  keys(prefix) { return Object.keys(this.entries).filter((k) => k.startsWith(prefix) && this.entries[k].v != null).sort(); }

  tick() {
    const ms = Date.now();
    this.last = ms > this.last.ms ? { ms, c: 0, d: this.deviceId } : { ms: this.last.ms, c: this.last.c + 1, d: this.deviceId };
    return this.last;
  }
  observe(s) {
    const now = Date.now(), m = Math.max(now, this.last.ms, s.ms);
    let c = 0;
    if (m === this.last.ms && m === s.ms) c = Math.max(this.last.c, s.c) + 1;
    else if (m === this.last.ms) c = this.last.c + 1;
    else if (m === s.ms) c = s.c + 1;
    this.last = { ms: m, c, d: this.deviceId };
  }
  set(k, v) {
    if (!validKey(k) || (v != null && v.length > MAX_VALUE)) return null;
    const cur = this.entries[k];
    if (cur && (cur.v ?? null) === (v ?? null)) return null;
    if (!cur && v == null) return null;
    const s = this.tick();
    this.seq += 1;
    const e = { k, s, q: this.seq };
    if (v != null) e.v = v;
    this.entries[k] = e;
    this.vector[this.deviceId] = this.seq;
    return e;
  }
  merge(list) {
    const applied = [];
    for (const e of list || []) {
      if (!validKey(e.k) || !(e.q > 0) || !e.s || !validId(e.s.d) || e.s.d === this.deviceId) continue;
      if (e.v != null && e.v.length > MAX_VALUE) continue;
      this.vector[e.s.d] = Math.max(this.vector[e.s.d] ?? 0, e.q);
      this.observe(e.s);
      const cur = this.entries[e.k];
      if (cur && !less(cur.s, e.s)) continue;
      this.entries[e.k] = e;
      applied.push(e);
    }
    return applied;
  }
  delta(peer) {
    return Object.values(this.entries)
      .filter((e) => e.q > (peer?.[e.s.d] ?? 0))
      .sort((a, b) => (a.s.d !== b.s.d ? (a.s.d < b.s.d ? -1 : 1) : a.q - b.q));
  }
}

// Tiny IndexedDB key-value store (this browser only).
const DB = "inly-sync", STORE = "kv";
let dbp = null;
function db() {
  if (!dbp) dbp = openDB().catch((e) => { dbp = null; throw e; });
  return dbp;
}
function openDB() {
  return new Promise((res, rej) => {
    if (!globalThis.indexedDB) return rej(new Error("This browser has no local storage for Inly."));
    const r = indexedDB.open(DB, 1);
    r.onupgradeneeded = () => r.result.createObjectStore(STORE);
    r.onsuccess = () => { r.result.onversionchange = () => { r.result.close(); dbp = null; }; res(r.result); };
    r.onerror = () => rej(r.error);
  });
}
export async function kvGet(key) {
  const d = await db();
  return new Promise((res, rej) => {
    const r = d.transaction(STORE).objectStore(STORE).get(key);
    r.onsuccess = () => res(r.result ?? null);
    r.onerror = () => rej(r.error);
  });
}
export async function kvSet(key, value) {
  const d = await db();
  return new Promise((res, rej) => {
    const t = d.transaction(STORE, "readwrite");
    if (value == null) t.objectStore(STORE).delete(key); else t.objectStore(STORE).put(value, key);
    t.oncomplete = () => res();
    t.onerror = () => rej(t.error);
  });
}
