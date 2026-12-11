"use strict";
const $ = id => document.getElementById(id);
const post = (path, value) => fetch(path, {
  method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(value),
  signal: AbortSignal.timeout(8000)
});
let viewer = false, control = false, epoch = 0, frameURL, frameRequest, mode = "tap", gesture;
const cursor = {x: .5, y: .5};
const frameTimes = [];

function clearFrame() {
  $("desktop").hidden = true;
  $("desktop").removeAttribute("src");
  $("desktop").classList.remove("stale");
  $("stale").hidden = true;
  $("cursor").hidden = true;
  if (frameURL) URL.revokeObjectURL(frameURL);
  frameURL = null;
  frameTimes.length = 0;
  $("rate").textContent = "";
  $("waiting").hidden = false;
}
function stale(on) {
  $("desktop").classList.toggle("stale", on);
  $("stale").hidden = !on || $("desktop").hidden;
}
function leave(message) {
  ++epoch;
  viewer = control = false;
  gesture = null;
  frameRequest?.abort();
  clearFrame();
  document.body.classList.remove("focus");
  $("focus").setAttribute("aria-pressed", "false");
  $("focus").textContent = "Hide controls";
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
function countFrame() {
  const now = performance.now();
  frameTimes.push(now);
  while (frameTimes.length && now - frameTimes[0] > 2000) frameTimes.shift();
  $("rate").textContent = frameTimes.length > 1 ? Math.round(frameTimes.length / 2) + " fps" : "";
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
      if (r.status === 204) { failures = 0; stale(false); $("feedback").textContent = ""; continue; }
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
      stale(false);
      countFrame();
      placeCursor();
      $("feedback").textContent = "";
    } catch {
      if (id !== epoch) return;
      // Keep the last picture on screen while retrying, so a brief Wi-Fi hiccup does not flash blank.
      seq = 0;
      if (++failures >= 4) return leave("Connection lost. Check Wi-Fi and start a new session on your Mac.");
      stale(true);
      await new Promise(r => setTimeout(r, 650));
    }
  }
}
$("pairForm").onsubmit = async e => {
  e.preventDefault();
  const button = e.target.querySelector("button");
  button.disabled = true;
  try {
    const code = $("code").value.replace(/\D/g, "");
    const r = await post("/pair", {code});
    if (!r.ok) throw Error(r.status === 403 ? "That code didn’t match. Check the eight digits on your Mac." : "Start a fresh session on your Mac.");
    $("code").value = "";
    if (!await openViewer()) throw Error("Pairing expired. Start again on your Mac.");
  } catch (error) { $("feedback").textContent = error.message || "Could not connect."; }
  finally { button.disabled = false; }
};
$("code").oninput = e => {
  const digits = e.target.value.replace(/\D/g, "").slice(0, 8);
  if (digits !== e.target.value) e.target.value = digits;
};
$("disconnect").onclick = async () => {
  try { const r = await post("/end", {}); if (!r.ok) throw Error(); leave("Disconnected."); }
  catch { leave("Connection closed here. Use Stop sharing on your Mac to end the session immediately."); }
};
$("focus").onclick = () => {
  const on = document.body.classList.toggle("focus");
  $("focus").setAttribute("aria-pressed", String(on));
  $("focus").textContent = on ? "Show controls" : "Hide controls";
};
document.addEventListener("visibilitychange", () => {
  if (!viewer) return;
  ++epoch; frameRequest?.abort(); clearFrame(); gesture = null;
  if (!document.hidden) readFrames(epoch);
});
window.addEventListener("pagehide", () => { ++epoch; frameRequest?.abort(); clearFrame(); });
window.addEventListener("pageshow", e => { if (e.persisted && viewer) readFrames(++epoch); });

const hints = {
  tap: "Tap to click. Press and hold to right-click.",
  pad: "Slide a finger to move the pointer, tap to click where it is.",
  double: "Tap once to send a double-click.",
  right: "Tap a point to open its context menu.",
  drag: "Trace from the item to where it should go, then lift.",
  scroll: "Swipe up or down over the area you want to scroll."
};
function setMode(next) {
  mode = next;
  document.querySelectorAll("[data-mode]").forEach(x => x.setAttribute("aria-pressed", String(x.dataset.mode === next)));
  $("gesture").textContent = hints[next];
  placeCursor();
}
document.querySelectorAll("[data-mode]").forEach(b => b.onclick = () => setMode(b.dataset.mode));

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
// Pointer moves are coalesced: only the newest position is sent, one request at a time.
let moving = false, pendingMove = null;
function sendMove(p) {
  pendingMove = p;
  if (moving) return;
  moving = true;
  queued = queued.then(async () => {
    while (pendingMove && viewer && control) {
      const next = pendingMove; pendingMove = null;
      try { await post("/input", {kind: "move", ...next}); } catch {}
    }
  }).finally(() => { moving = false; });
}
const clamp = v => Math.max(0, Math.min(1, v));
function point(e) {
  const box = $("desktop").getBoundingClientRect();
  return {x: clamp((e.clientX-box.left)/box.width), y: clamp((e.clientY-box.top)/box.height)};
}
function placeCursor() {
  const dot = $("cursor"), image = $("desktop");
  dot.hidden = mode !== "pad" || image.hidden || !control;
  if (dot.hidden) return;
  dot.style.left = image.offsetLeft + cursor.x * image.offsetWidth + "px";
  dot.style.top = image.offsetTop + cursor.y * image.offsetHeight + "px";
}
window.addEventListener("resize", placeCursor);

const desktop = $("desktop");
desktop.oncontextmenu = e => e.preventDefault();
desktop.onpointerdown = e => {
  if (!control || !e.isPrimary || gesture) { cancelGesture(); return; }
  desktop.setPointerCapture(e.pointerId);
  gesture = {id:e.pointerId, start:point(e), y:e.clientY, x:e.clientX, lastX:e.clientX, lastY:e.clientY, mode, moved:false};
  if (mode === "tap") gesture.hold = setTimeout(() => {
    if (!gesture || gesture.moved) return;
    gesture.held = true;
    navigator.vibrate?.(10);
    send({kind:"right", ...gesture.start});
  }, 550);
};
function cancelGesture() { if (gesture) clearTimeout(gesture.hold); gesture = null; }
desktop.onpointercancel = desktop.onlostpointercapture = cancelGesture;
desktop.onpointermove = e => {
  if (!gesture || gesture.id !== e.pointerId) return;
  if (Math.hypot(e.clientX-gesture.x, e.clientY-gesture.y) >= 12) gesture.moved = true;
  if (gesture.mode !== "pad") return;
  const box = desktop.getBoundingClientRect();
  // A little acceleration makes long moves comfortable without losing precision on small ones.
  const dx = e.clientX-gesture.lastX, dy = e.clientY-gesture.lastY;
  const speed = Math.min(2.5, 1 + Math.hypot(dx, dy) / 18);
  gesture.lastX = e.clientX; gesture.lastY = e.clientY;
  cursor.x = clamp(cursor.x + dx * speed / box.width);
  cursor.y = clamp(cursor.y + dy * speed / box.height);
  placeCursor();
  sendMove({...cursor});
};
desktop.onpointerup = e => {
  if (!gesture || gesture.id !== e.pointerId) return;
  const g = gesture; cancelGesture();
  if (g.held) return;
  const end = point(e);
  if (g.mode === "drag") send({kind:"drag", ...g.start, endX:end.x, endY:end.y});
  else if (g.mode === "scroll") send({kind:"scroll", ...g.start, delta:Math.max(-1600,Math.min(1600,Math.round((e.clientY-g.y)*3)))});
  else if (g.mode === "pad") { if (!g.moved) send({kind:"tap", ...cursor}); }
  else if (!g.moved) send({kind:g.mode, ...end});
};
$("typing").onsubmit = async e => {
  e.preventDefault(); const field = $("text"); const text = field.value;
  if (text && await send({kind:"text",text}) && field.value === text) field.value = "";
};
const keys = {
  return:"Return", delete:"Backspace", tab:"Tab", escape:"Esc",
  left:"←", up:"↑", down:"↓", right:"→",
  copy:"Copy", cut:"Cut", paste:"Paste", undo:"Undo",
  selectAll:"Select all", find:"Find", spotlight:"Spotlight", switchApp:"Switch app",
  closeWindow:"Close window", missionControl:"Mission Control", lock:"Lock Mac"
};
for (const [key,label] of Object.entries(keys)) {
  const b = document.createElement("button"); b.type = "button"; b.textContent = label;
  b.onclick = () => send({kind:"key",key}); $("keys").append(b);
}
openViewer().catch(() => { $("feedback").textContent = "Check that your Mac is sharing on the same Wi-Fi."; });
