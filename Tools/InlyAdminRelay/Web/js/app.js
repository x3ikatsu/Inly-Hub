// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly on the web (local only, groundwork for Android). A sync device like the iPhone: it pairs once with the Mac,
// keeps its own copy of the app state, and continues Inly SI chats, Bloodbook and Goals where another device left off.
// Inly SI never runs here: a message typed here is answered on-device by Ry's iPhone.

import { Replica, kvGet, kvSet } from "./replica.js";
import * as P from "./protocol.js";
import * as C from "./crypto.js";
import { h, Mark, DeviceBar, Card, Banner, Toast, Bubble, Tabs, ago, kindLabel, screenLabel } from "./ui.js";

const root = document.getElementById("app");
const S = { me: null, peer: null, replica: null, session: null, online: new Map(), view: "home", chat: null, goal: null,
  lastLocalFocus: 0, banner: null, connecting: false, error: "", pairing: false, myNewAsks: new Set() };

function deviceName() {
  const ua = navigator.userAgent;
  const browser = /Edg\//.test(ua) ? "Edge" : /Chrome\//.test(ua) ? "Chrome" : /Firefox\//.test(ua) ? "Firefox" : /Safari\//.test(ua) ? "Safari" : "Browser";
  const os = /Android/.test(ua) ? "Android" : /iPhone/.test(ua) ? "iPhone" : /iPad/.test(ua) ? "iPad" : /Mac/.test(ua) ? "Mac" : /Windows/.test(ua) ? "Windows" : "web";
  return `${browser} on ${os}`;
}

async function boot() {
  let me = await kvGet("me");
  if (!me) { me = { id: "web-" + C.hex(C.random(12)), name: deviceName(), kind: "web", app: "Inly web 1" }; await kvSet("me", me); }
  S.me = me;
  S.peer = await kvGet("peer");
  S.replica = new Replica(me.id, await kvGet("replica"));
  S.lastLocalFocus = (await kvGet("lastLocalFocus")) || 0;
  // A pairing link (from Inly Admin's QR code) carries the one-time code in the fragment, which never reaches a server.
  const pairCode = /^#pair=(\d{6})$/.exec(location.hash)?.[1];
  if (pairCode) history.replaceState(null, "", location.pathname);
  const v = location.hash.replace("#", "").split("/");
  if (v[0] && !pairCode) { S.view = v[0]; S.chat = v[0] === "si" ? v[1] || null : null; }
  render();
  if (pairCode && !S.peer) await pairWith(pairCode);
  if (S.peer) connect();
  // A pairing link opened in a tab that already shows Inly, and the browser's back button.
  window.addEventListener("hashchange", () => {
    const code = /^#pair=(\d{6})$/.exec(location.hash)?.[1];
    if (code) { history.replaceState(null, "", location.pathname); if (!S.peer) pairWith(code).then(() => S.peer && connect()); return; }
    const [view, chat] = location.hash.replace("#", "").split("/");
    if (S.peer && view && (view !== S.view || (view === "si" && (chat || null) !== S.chat))) go(view, { chat: view === "si" ? chat || null : null });
  });
  if ("serviceWorker" in navigator && window.isSecureContext) navigator.serviceWorker.register("sw.js").catch(() => {});
  document.addEventListener("visibilitychange", () => { if (!document.hidden) { if (!S.session) connect(); followIfNewer(true); } });
  window.addEventListener("online", () => { if (!S.session) connect(); });
  setInterval(() => { if (S.session) S.session.send({ t: "presence", presence: [presence()] }); else if (S.peer && !S.connecting) connect(); render(); }, 25000);
}

async function pairWith(code) {
  if (S.pairing) return;
  S.pairing = true; S.error = ""; render();
  try { S.peer = await P.pair(S.me, code); await kvSet("peer", S.peer); Toast(`Paired with ${S.peer.name} · ${S.peer.fingerprint}`); }
  catch (e) { S.error = e.message; }
  S.pairing = false; render();
}

const presence = () => ({ device: S.me, screen: S.view, at: Date.now() });
let saveTimer = null;
function persist() { clearTimeout(saveTimer); saveTimer = setTimeout(() => kvSet("replica", S.replica.toJSON()), 400); }

async function connect() {
  if (S.connecting || !S.peer) return;
  S.connecting = true;
  try {
    S.session = await P.connect(S.me, S.peer, onMessage, () => { S.session = null; S.online.clear(); render(); setTimeout(connect, 4000); });
    S.error = "";
    S.session.send({ t: "hello", device: S.me, vector: S.replica.vector, presence: [presence()] });
    write("device." + S.me.id, S.me);
    followIfNewer(true);
  } catch (e) {
    S.session = null;
    S.error = e.message;
    if (/isn't paired/.test(e.message)) { S.peer = null; await kvSet("peer", null); }
  } finally {
    S.connecting = false;
    render();
  }
}

function onMessage(m) {
  if (m.t === "hello") {
    const d = S.replica.delta(m.vector || {});
    for (let i = 0; i < d.length; i += 300) S.session.send({ t: "delta", entries: d.slice(i, i + 300) });
    mergePresence(m.presence);
  } else if (m.t === "delta") {
    const applied = S.replica.merge(m.entries);
    if (applied.length) {
      persist();
      for (const e of applied) {
        if (!e.k.startsWith("si.ask.") || !S.myNewAsks.has(e.k.slice(7))) continue;
        const a = S.replica.json(e.k);
        if (a?.state === "answered" && a.chat && S.view === "si" && S.chat?.startsWith("new-")) { S.myNewAsks.delete(a.id); go("si", { chat: a.chat }); }
      }
      if (applied.some((e) => e.k === "nav.focus")) followIfNewer(false);
      render();
    }
  } else if (m.t === "presence") {
    mergePresence(m.presence);
  }
}

function mergePresence(list) {
  for (const p of list || []) if (p.device?.id && p.device.id !== S.me.id) S.online.set(p.device.id, p);
  const cutoff = Date.now() - 70000;
  for (const [id, p] of S.online) if (p.at < cutoff) S.online.delete(id);
  render();
}

/** Local write: update this copy, then send the change to the Mac (which passes it on to the iPhone). */
function write(k, value) {
  const e = S.replica.set(k, value == null ? null : JSON.stringify(value));
  if (!e) return;
  persist();
  S.session?.send({ t: "delta", entries: [e] });
}

const devices = () => S.replica.keys("device.").map((k) => S.replica.json(k)).filter(Boolean);
const nameOf = (id) => S.replica.json("device." + id)?.name || S.online.get(id)?.device?.name || "your other device";
const phone = () => devices().find((d) => d.kind === "iphone" || d.kind === "ipad" || d.kind === "android");

// ---- following: the devices act as one ----

function go(view, opts = {}) {
  S.view = view;
  S.chat = opts.chat !== undefined ? opts.chat : view === "si" ? S.chat : null;
  S.goal = opts.goal ?? null;
  location.hash = view === "si" && S.chat ? `si/${S.chat}` : view;
  if (!opts.remote) {
    S.lastLocalFocus = Date.now();
    kvSet("lastLocalFocus", S.lastLocalFocus);
    const chat = S.chat && !S.chat.startsWith("new-") ? S.chat : undefined;
    write("nav.focus", { screen: view, chat, by: S.me.id, byName: S.me.name, at: Date.now() });
    if (view === "goals") write("goals.review", { open: true, goal: S.goal || undefined, by: S.me.id, at: Date.now() });
    S.session?.send({ t: "presence", presence: [presence()] });
  }
  S.banner = null;
  render();
}

function applyFocus(f) {
  const view = ["si", "bloodbook", "goals", "home"].includes(f.screen) ? f.screen : f.screen === "rr" ? "bloodbook" : "home";
  S.lastLocalFocus = Math.max(S.lastLocalFocus, f.at);
  kvSet("lastLocalFocus", S.lastLocalFocus);
  go(view, { chat: f.chat ?? null, remote: true });
}

/** Opening or returning to this tab jumps to where another device was last, if that's newer. While you're here, it only offers. */
function followIfNewer(onReturn) {
  const f = S.replica.json("nav.focus");
  if (!f || f.by === S.me.id || f.at <= S.lastLocalFocus) return;
  if (onReturn) {
    if (Date.now() - f.at < 30 * 60 * 1000) { applyFocus(f); Toast(`Picked up from ${f.byName || nameOf(f.by)}`); }
  } else {
    S.banner = { text: `${f.byName || nameOf(f.by)} is in ${screenLabel(f.screen)}`, action: "Follow", f };
  }
  render();
}

function handoff(screen, extra = {}) {
  const p = phone();
  if (!p) { Toast("Pair your iPhone first"); return; }
  write("nav.handoff", { screen, ...extra, to: p.id, by: S.me.id, byName: S.me.name, at: Date.now() });
  Toast(S.online.has(p.id) ? `Opening on ${p.name}` : `${p.name} will open it next time Inly is open there`);
}

// ---- views ----

function PairView() {
  const input = h("input", { class: "code", inputmode: "numeric", autocomplete: "one-time-code", maxlength: "7", placeholder: "000 000", "aria-label": "Six-digit code" });
  const status = h("p", { class: "status", role: "status" }, S.pairing ? "Pairing…" : S.error || "");
  let busy = false;
  const submit = async () => {
    if (busy) return;
    busy = true;
    status.textContent = "Pairing…";
    try {
      const peer = await P.pair(S.me, input.value);
      S.peer = peer; await kvSet("peer", peer);
      Toast(`Paired with ${peer.name} · ${peer.fingerprint}`);
      connect();
    } catch (e) { status.textContent = e.message; input.value = ""; }
    busy = false;
  };
  input.addEventListener("input", () => { if ((input.value.match(/\d/g) || []).length === 6) submit(); });
  return h("main", { class: "pair" },
    Mark({ size: 64 }),
    h("h1", {}, "Pair this browser"),
    h("p", { class: "sub" }, "One time only. In Inly Admin open Devices › Pair a browser, or run ", h("code", {}, "inlyadmin-relay web-pair"), " on your Mac, then type the code."),
    input, status,
    h("p", { class: "fine" }, "Only your own devices can pair. Everything stays on your Mac and your own network."));
}

function chatList() {
  return S.replica.keys("si.chat.").map((k) => S.replica.json(k)).filter(Boolean).sort((a, b) => b.lastAt - a.lastAt);
}

function HomeView() {
  const f = S.replica.json("nav.focus");
  const kids = [];
  if (f && f.by !== S.me.id) {
    kids.push(Card({ glow: true, title: `Continue from ${f.byName || nameOf(f.by)}`, sub: `${screenLabel(f.screen)} · ${ago(f.at)}`, action: "Continue here", onAction: () => applyFocus(f) }));
  }
  const chats = chatList();
  kids.push(Card({ title: "Inly SI", sub: chats[0] ? `${chats[0].title || "Chat"} · ${ago(chats[0].lastAt)}` : "No chats yet", action: chats[0] ? "Open chat" : "New chat",
    onAction: () => go("si", { chat: chats[0]?.id ?? "new-" + C.hex(C.random(8)) }) }));
  const bb = S.replica.json("bb.stay");
  kids.push(Card({ title: "Bloodbook", sub: bb ? `Stay point from ${nameOf(bb.by)} · ${ago(bb.savedAt)}` : "No stay point yet", action: "Open", onAction: () => go("bloodbook") }));
  const g = S.replica.json("goals.snapshot");
  kids.push(Card({ title: "Goals", sub: g ? `${g.goals.length} goal${g.goals.length === 1 ? "" : "s"}${g.lastRun ? " · " + g.lastRun : ""}` : "Waiting for your Mac", action: "Review", onAction: () => go("goals") }));
  kids.push(Card({ title: "Your devices", children: [h("ul", { class: "devices" }, ...devices().map((d) => {
    const p = S.online.get(d.id);
    return h("li", {}, h("span", { class: "dot" + (p || d.id === S.me.id ? " on" : "") }), h("b", {}, d.name), h("span", { class: "sub" },
      d.id === S.me.id ? " · this browser" : p ? ` · ${screenLabel(p.screen)}` : ` · ${kindLabel(d.kind)}, away`));
  }))] }));
  return h("main", {}, ...kids);
}

function SIView() {
  if (!S.chat) {
    const chats = chatList();
    return h("main", {},
      h("div", { class: "row" }, h("h1", {}, "Inly SI"), h("button", { class: "line-btn small", onclick: () => go("si", { chat: "new-" + C.hex(C.random(8)) }) }, "New chat")),
      chats.length ? h("ul", { class: "list" }, ...chats.map((c) => h("li", {}, h("button", { onclick: () => go("si", { chat: c.id }) },
        h("b", {}, c.title || "Chat"), h("span", { class: "sub" }, ago(c.lastAt)))))) :
        h("p", { class: "sub" }, "Your chats appear here once your iPhone is nearby."));
  }
  const id = S.chat.startsWith("new-") ? null : S.chat;
  const msgs = S.replica.keys("si.msg.").map((k) => S.replica.json(k)).filter((m) => m && id && m.chat === id).sort((a, b) => a.at - b.at);
  const asks = S.replica.keys("si.ask.").map((k) => S.replica.json(k)).filter((a) => a && a.state === "pending" && (a.chat || null) === id);
  const p = phone();
  const box = h("textarea", { rows: "1", placeholder: "Message Inly SI", "aria-label": "Message" });
  const send = () => {
    const text = box.value.trim();
    if (!text) return;
    const askId = crypto.randomUUID();
    if (!id) S.myNewAsks.add(askId);
    write("si.ask." + askId, { id: askId, chat: id || undefined, text, by: S.me.id, byName: S.me.name, at: Date.now(), state: "pending" });
    box.value = "";
    box.blur();
    render();
  };
  box.addEventListener("keydown", (e) => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); send(); } });
  const chat = id ? S.replica.json("si.chat." + id) : null;
  return h("main", { class: "chat" },
    h("div", { class: "row" }, h("button", { class: "back", onclick: () => go("si", { chat: null }) }, "‹ Chats"), h("b", {}, chat?.title || "New chat"),
      p ? h("button", { class: "line-btn small", onclick: () => handoff("si", { chat: id || undefined }) }, `On ${p.name}`) : null),
    h("div", { class: "thread" }, ...msgs.map((m) => Bubble(m)), ...asks.map((a) => Bubble({ role: "me", text: a.text, at: a.at }, true))),
    h("p", { class: "fine" }, p && S.online.has(p.id) ? `Inly SI answers on ${p.name}, on-device.` : "Inly SI answers on your iPhone, on-device. It replies when Inly is open there."),
    h("div", { class: "composer" }, box, h("button", { class: "line-btn", onclick: send }, "Send")));
}

function BloodbookView() {
  const bb = S.replica.json("bb.stay");
  const p = phone();
  return h("main", {},
    h("h1", {}, "Bloodbook"),
    Card({ glow: !!bb, title: bb ? "Your stay point" : "No stay point yet",
      sub: bb ? `Saved on ${nameOf(bb.by)} · ${ago(bb.savedAt)}. Opening Bloodbook on any paired iPhone resumes this exact frame.` :
        "When you choose Stay in Bloodbook, the point you stayed at shows here and on your other devices.",
      action: p ? `Continue on ${p.name}` : null, onAction: () => handoff("bloodbook") }),
    Card({ title: "RR", sub: "RR opens on your iPhone and picks up there too.", action: p ? `Open RR on ${p.name}` : null, onAction: () => handoff("rr") }));
}

function GoalsView() {
  const g = S.replica.json("goals.snapshot");
  if (!g) return h("main", {}, h("h1", {}, "Goals"), h("p", { class: "sub" }, "Waiting for your Mac to share Goals."));
  const icon = { done: "✓", held: "‖", blocked: "×", next: "·", running: "›" };
  const p = phone();
  return h("main", {},
    h("div", { class: "row" }, h("h1", {}, "Goals"), p ? h("button", { class: "line-btn small", onclick: () => handoff("goals", { goal: S.goal || undefined }) }, `On ${p.name}`) : null),
    g.lastRun ? h("p", { class: "sub" }, g.lastRun) : null,
    g.goals.length ? null : h("p", { class: "sub" }, "No goals are in play."),
    ...g.goals.map((goal) => {
      const open = S.goal === goal.id;
      return h("section", { class: "card" + (open ? " glow" : "") },
        h("button", { class: "goal-head", "aria-expanded": open ? "true" : "false", onclick: () => go("goals", { goal: open ? null : goal.id }) }, h("h2", {}, goal.text)),
        h("p", { class: "sub" }, `Done when: ${goal.definitionOfDone}`),
        open ? h("ul", { class: "steps" }, ...goal.items.map((it) => h("li", { class: it.state },
          h("span", { class: "st" }, icon[it.state] || "·"), it.text, it.holdReason ? h("em", {}, ` — ${it.holdReason}`) : null))) : null);
    }));
}

function render() {
  const active = document.activeElement;
  if (active && (active.tagName === "TEXTAREA" || active.classList?.contains("code")) && active.value) return; // never wipe what Ry is typing
  root.replaceChildren();
  if (!S.peer) { root.append(PairView()); return; }
  root.append(h("header", {},
    h("button", { class: "brand", onclick: () => go("home"), "aria-label": "Inly home" }, Mark({ size: 26, flat: !S.session }), h("span", {}, "Inly")),
    DeviceBar({ me: S.me, devices: devices(), online: S.online })));
  if (!S.session) root.append(h("div", { class: "offline", role: "status" }, S.connecting ? "Connecting to your Mac…" : S.error || "Your Mac isn't reachable. Showing what this browser last saw."));
  if (S.banner) root.append(Banner({ text: S.banner.text, action: S.banner.action, onAction: () => applyFocus(S.banner.f), onDismiss: () => { S.banner = null; render(); } }));
  root.append(({ home: HomeView, si: SIView, bloodbook: BloodbookView, goals: GoalsView }[S.view] || HomeView)());
  root.append(Tabs({ current: S.view, onPick: (v) => go(v, { chat: v === "si" ? null : undefined }) }));
}

boot().catch((e) => {
  root.replaceChildren(h("main", { class: "pair" }, Mark({ size: 64, flat: true }), h("h1", {}, "Inly can't start here"),
    h("p", { class: "sub" }, e?.message || "This browser blocked local storage. Try a normal (not private) window.")));
});
