"use strict";
const $ = id => document.getElementById(id);
const post = (path, value) => fetch(path, {
  method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(value),
  signal: AbortSignal.timeout(8000)
});
let viewer = false, control = false, epoch = 0, frameURL, frameRequest, mode = "tap", gesture;
function clearFrame() {
  $("desktop").hidden = true;
  $("desktop").removeAttribute("src");
  if (frameURL) URL.revokeObjectURL(frameURL);
  frameURL = null;
  $("waiting").hidden = false;
}
function leave(message) {
  ++epoch;
  viewer = control = false;
  gesture = null;
  frameRequest?.abort();
  clearFrame();
  $("pair").hidden = false;
  $("viewer").hidden = true;
  $("badge").textContent = "Local connection";
  $("badge").classList.remove("live");
  $("feedback").textContent = message;
  $("text").value = $("code").value = "";
}
async function openViewer() {
  const res = await fetch("/state", {signal: AbortSignal.timeout(8000)});
  if (!res.ok) return false;
  const state = await res.json();
  viewer = true;
  control = state.control;
  $("pair").hidden = true;
  $("viewer").hidden = false;
  $("control").hidden = !control;
  $("desktop").classList.toggle("interactive", control);
  $("badge").textContent = control ? "Remote control" : "View only";
  $("badge").classList.add("live");
  $("feedback").textContent = "";
  readFrames(++epoch);
  return true;
}
async function readFrames(id) {
  let seq = 0, failures = 0;
  while (id === epoch && !document.hidden) {
    try {
      frameRequest = new AbortController();
      const timer = setTimeout(() => frameRequest?.abort(), 8000);
      let r;
      try { r = await fetch("/frame?after=" + seq, {signal: frameRequest.signal}); }
      finally { clearTimeout(timer); }
      if (id !== epoch) return;
      if (r.status === 401 || r.status === 410) return leave("Session ended. Start sharing again on your Mac.");
      if (r.status === 204) { failures = 0; $("feedback").textContent = ""; continue; }
      if (!r.ok) throw Error();
      const next = URL.createObjectURL(await r.blob());
      try {
        const buffer = new Image();
        buffer.src = next;
        await buffer.decode();
      } catch (error) { URL.revokeObjectURL(next); throw error; }
      if (id !== epoch) { URL.revokeObjectURL(next); return; }
      $("desktop").src = next;
      $("desktop").hidden = false;
      $("waiting").hidden = true;
      if (frameURL) URL.revokeObjectURL(frameURL);
      frameURL = next;
      seq = Number(r.headers.get("X-Frame"));
      failures = 0;
      $("feedback").textContent = "";
    } catch {
      if (id !== epoch) return;
      clearFrame(); seq = 0;
      if (++failures >= 4) return leave("Connection lost. Check Wi-Fi and start a new session on your Mac.");
      $("feedback").textContent = "Reconnecting to your Mac…";
      await new Promise(r => setTimeout(r, 650));
    }
  }
}
$("pairForm").onsubmit = async e => {
  e.preventDefault();
  const button = e.target.querySelector("button");
  button.disabled = true;
  try {
    const r = await post("/pair", {code: $("code").value});
    if (!r.ok) throw Error(r.status === 403 ? "Check the eight-digit code on your Mac." : "Start a fresh session on your Mac.");
    $("code").value = "";
    if (!await openViewer()) throw Error("Pairing expired. Start again on your Mac.");
  } catch (error) { $("feedback").textContent = error.message || "Could not connect."; }
  finally { button.disabled = false; }
};
$("disconnect").onclick = async () => {
  try { const r = await post("/end", {}); if (!r.ok) throw Error(); leave("Disconnected."); }
  catch { leave("Connection closed here. Use Stop sharing on your Mac to end the session immediately."); }
};
document.addEventListener("visibilitychange", () => {
  if (!viewer) return;
  ++epoch; frameRequest?.abort(); clearFrame(); gesture = null;
  if (!document.hidden) readFrames(epoch);
});
window.addEventListener("pagehide", () => { ++epoch; frameRequest?.abort(); clearFrame(); });
window.addEventListener("pageshow", e => { if (e.persisted && viewer) readFrames(++epoch); });
const hints = {tap:"Tap a point on the desktop to click.",double:"Tap once to send a double-click.",right:"Tap a point to open its context menu.",drag:"Trace from the item to its destination, then lift.",scroll:"Swipe vertically over the area you want to scroll."};
document.querySelectorAll("[data-mode]").forEach(b => b.onclick = () => {
  mode = b.dataset.mode;
  document.querySelectorAll("[data-mode]").forEach(x => x.setAttribute("aria-pressed", String(x === b)));
  $("gesture").textContent = hints[mode];
});
let queued = Promise.resolve();
function send(input) {
  const id = epoch;
  const operation = queued.then(async () => {
    if (!viewer || !control || id !== epoch) return false;
    const r = await post("/input", input);
    if (id !== epoch) return false;
    if (r.status === 401 || r.status === 410) { leave("Session ended."); return false; }
    if (!r.ok) throw Error("Your Mac could not accept the input.");
    return true;
  });
  queued = operation.catch(() => {});
  return operation.catch(() => { $("feedback").textContent = "Input could not be confirmed. Check the desktop before trying again."; return false; });
}
function point(e) {
  const box = $("desktop").getBoundingClientRect();
  const clamp = v => Math.max(0, Math.min(1, v));
  return {x: clamp((e.clientX-box.left)/box.width), y: clamp((e.clientY-box.top)/box.height)};
}
const desktop = $("desktop");
desktop.oncontextmenu = e => e.preventDefault();
desktop.onpointerdown = e => {
  if (!control || !e.isPrimary || gesture) { gesture = null; return; }
  desktop.setPointerCapture(e.pointerId);
  gesture = {id:e.pointerId, start:point(e), y:e.clientY, x:e.clientX, mode};
};
desktop.onpointercancel = desktop.onlostpointercapture = () => { gesture = null; };
desktop.onpointerup = e => {
  if (!gesture || gesture.id !== e.pointerId) return;
  const g = gesture; gesture = null;
  const end = point(e);
  if (g.mode === "drag") send({kind:"drag", ...g.start, endX:end.x, endY:end.y});
  else if (g.mode === "scroll") send({kind:"scroll", ...g.start, delta:Math.max(-1600,Math.min(1600,Math.round((e.clientY-g.y)*3)))});
  else if (Math.hypot(e.clientX-g.x, e.clientY-g.y) < 12) send({kind:g.mode, ...end});
};
$("typing").onsubmit = async e => {
  e.preventDefault(); const field = $("text"); const text = field.value;
  if (text && await send({kind:"text",text}) && field.value === text) field.value = "";
};
for (const [key,label] of Object.entries({return:"Return",delete:"Backspace",tab:"Tab",escape:"Esc",left:"←",up:"↑",down:"↓",right:"→",copy:"Copy",paste:"Paste",selectAll:"Select all",undo:"Undo",spotlight:"Spotlight",switchApp:"Switch app"})) {
  const b = document.createElement("button"); b.textContent = label;
  b.onclick = () => send({kind:"key",key}); $("keys").append(b);
}
openViewer().catch(() => { $("feedback").textContent = "Check that your Mac is sharing on the same Wi-Fi."; });
