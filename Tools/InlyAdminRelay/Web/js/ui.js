// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Framework-light components: plain functions that return DOM nodes. Each maps to one Android Compose component later.

export function h(tag, attrs = {}, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k.startsWith("on")) el.addEventListener(k.slice(2).toLowerCase(), v);
    else if (k === "class") el.className = v;
    else el.setAttribute(k, v === true ? "" : v);
  }
  for (const kid of kids.flat()) if (kid != null && kid !== false) el.append(kid.nodeType ? kid : document.createTextNode(String(kid)));
  return el;
}

/** The Inly mark: two thin crossed strokes, glowing red. `flat` draws the single horizontal line used while connecting. */
export function Mark({ size = 28, flat = false } = {}) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("viewBox", "0 0 40 40");
  svg.setAttribute("width", size); svg.setAttribute("height", size);
  svg.setAttribute("class", "mark" + (flat ? " flat" : ""));
  svg.setAttribute("aria-hidden", "true");
  const line = (x1, y1, x2, y2) => {
    const l = document.createElementNS(ns, "line");
    Object.entries({ x1, y1, x2, y2 }).forEach(([k, v]) => l.setAttribute(k, v));
    svg.append(l);
  };
  if (flat) line(4, 20, 36, 20); else { line(8, 8, 32, 32); line(32, 8, 8, 32); }
  return svg;
}

export function ago(ms) {
  if (!ms) return "";
  const s = Math.max(0, (Date.now() - ms) / 1000);
  if (s < 50) return "just now";
  if (s < 3600) return `${Math.round(s / 60)} min ago`;
  if (s < 86400) return `${Math.round(s / 3600)} h ago`;
  return new Date(ms).toLocaleDateString(undefined, { month: "short", day: "numeric" });
}

export const kindLabel = (k) => ({ iphone: "iPhone", ipad: "iPad", mac: "Mac", web: "Browser", android: "Android" })[k] || "Device";
export const screenLabel = (s) => ({ home: "Home", si: "Inly SI", bloodbook: "Bloodbook", rr: "RR", goals: "Goals", settings: "Settings",
  profile: "Profile", about: "About", "luv.a": "LUV", "luv.b": "LUV", "luv.c": "LUV" })[s] || "Inly";

/** "You're on …" pill plus a dot for every paired device that's online right now. */
export function DeviceBar({ me, devices, online }) {
  return h("div", { class: "devicebar", role: "status", "aria-label": "Your devices" },
    h("span", { class: "you" }, h("span", { class: "dot on" }), `You're on ${me.name}`),
    ...devices.filter((d) => d.id !== me.id).map((d) => {
      const p = online.get(d.id);
      return h("span", { class: "peer" + (p ? " live" : ""), title: p ? `${d.name} · ${screenLabel(p.screen)}` : `${d.name} · away` },
        h("span", { class: "dot" + (p ? " on" : "") }), d.name, p?.screen ? h("em", {}, ` · ${screenLabel(p.screen)}`) : null);
    }));
}

export function Card({ title, sub, action, onAction, children, glow = false }) {
  return h("section", { class: "card" + (glow ? " glow" : "") },
    title ? h("h2", {}, title) : null,
    sub ? h("p", { class: "sub" }, sub) : null,
    ...(children || []),
    action ? h("button", { class: "line-btn", onclick: onAction }, action) : null);
}

export function Banner({ text, action, onAction, onDismiss }) {
  return h("div", { class: "banner", role: "status" },
    h("span", {}, text),
    action ? h("button", { class: "line-btn small", onclick: onAction }, action) : null,
    h("button", { class: "x", "aria-label": "Dismiss", onclick: onDismiss }, "×"));
}

export function Toast(text) {
  const t = h("div", { class: "toast", role: "status" }, text);
  document.body.append(t);
  requestAnimationFrame(() => t.classList.add("in"));
  setTimeout(() => { t.classList.remove("in"); setTimeout(() => t.remove(), 400); }, 2600);
}

export function Bubble(m, pending = false) {
  return h("div", { class: `bubble ${m.role === "me" ? "me" : "inly"}${pending ? " pending" : ""}${m.notice ? " notice" : ""}` },
    h("p", {}, m.text),
    h("span", { class: "meta" }, pending ? "Waiting for your iPhone to answer on-device" : ago(m.at)));
}

export function Tabs({ current, onPick }) {
  const items = [["home", "Home"], ["si", "Inly SI"], ["bloodbook", "Bloodbook"], ["goals", "Goals"]];
  return h("nav", { class: "tabs", "aria-label": "Inly" },
    ...items.map(([id, label]) => h("button", { class: current === id ? "on" : "", "aria-current": current === id ? "page" : null, onclick: () => onPick(id) }, label)));
}
