// A shared page (ADR 0064): the picture of a web pane's page on the host, and what is done to it here. A paired Mac shows this in the pane, with its own
// address bar (which reads and drives it through `window.varnickShared`); the phone's tab view frames it with `?bar=1`, which brings a bar of its own.

const $ = (id) => document.getElementById(id);
const pane = location.pathname.split("/").pop();
const bar = new URLSearchParams(location.search).get("bar") === "1";
const apple = /Mac|iPhone|iPad/.test(navigator.platform);
const stage = $("stage"), canvas = $("screen"), context = canvas.getContext("2d"), keys = $("keys");
const unreachable = "The host isn't answering: it may be asleep or offline. This comes back by itself.";
const unlisted = "This machine isn't listed on the host, so it can't see the page.";
/** Said when the host answers and no picture follows (`awaitPicture`). A slow link and a list left open on the host do that too, so the restart is for a wait that lasts. */
const pictureless = "No picture from the page yet. A slow link or a list left open on the host can do this. If it lasts, restart Varnick on the host.";
const gones = {
  unlisted,
  local: "The page is now at an address on the host, which is shown another way.",
  private: "The host's pane shows something that isn't shared, such as a file on it.",
};
/** A character nothing types: it keeps Backspace from being lost in an empty box. */
const filler = "\u200b";

let socket = null, retry = null, retries = 0, heard = 0, hideTimer = null, pictureWait = null;
/** Whether the host still owes a picture, and what it last said is why it shows no page. */
let owed = false, why = "";
/** The page's size in points as the last frame had it, and what one of those points is drawn as. */
let shown = null, scale = 1, zoom = 1, asked = "";
let state = { url: "", title: "", back: false, forward: false, fields: [] };
let gone = null;
/** What the host's page had selected, waiting for the Mac to take it (`state()`), and the copy a press here is waiting on. */
let taken = null, copying = null;

const send = (message) => { if (socket?.readyState === 1) socket.send(JSON.stringify(message)); };

function status(text) {
  $("status").textContent = text;
  $("status").hidden = text === "";
  if (text !== "") for (const id of ["dialog", "select", "chooser"]) $(id).hidden = true;
}

/** Starts, or starts again, the wait after which the lack of a picture is said, after the host's own reason when it gave one. */
function awaitPicture() {
  owed = true;
  clearTimeout(pictureWait);
  pictureWait = setTimeout(() => status(why ? `${why} If this lasts, restart Varnick on the host.` : pictureless), 10_000);
}

function toast(text) {
  $("toast").textContent = text;
  $("toast").hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { $("toast").hidden = true; }, 3000);
}

// ---------------------------------------------------------------------------------------------------------------
// The channel

function connect() {
  clearTimeout(retry);
  retry = null;
  if (socket) return;
  const next = new WebSocket(`wss://${location.host}/ws/shared?pane=${encodeURIComponent(pane)}`);
  next.binaryType = "arraybuffer";
  socket = next;
  heard = Date.now();
  next.onopen = () => {
    heard = Date.now();
    asked = "";
    why = "";
    size();
    awaitPicture();
  };
  next.onmessage = (event) => {
    if (socket !== next) return;
    heard = Date.now();
    if (typeof event.data === "string") return receive(JSON.parse(event.data));
    // Only a picture ends the back-off: a refused view hears why on every try.
    retries = 0;
    frame(event.data);
  };
  next.onclose = (event) => {
    if (socket !== next) return;
    drop();
    if (event.code === 4004) status(unlisted);
    // What the host said before closing stays up.
    else if (gone === null && why === "") status(unreachable);
    if (!document.hidden) retry = setTimeout(connect, Math.min(5000, 500 * 2 ** retries++));
  };
}

function drop() {
  clearTimeout(pictureWait);
  const old = socket;
  socket = null;
  buttons = 0;
  held.clear();
  old?.close();
}

// A host that sleeps says nothing: silence is the sign. A picture nobody sees isn't asked for, and its size stops being the host page's.
setInterval(() => {
  send({ t: "ping" });
  if (socket && Date.now() - heard > 10_000) {
    drop();
    status(unreachable);
    connect();
  }
}, 3000);
document.addEventListener("visibilitychange", () => {
  clearTimeout(hideTimer);
  if (!document.hidden) return connect();
  hideTimer = setTimeout(() => { clearTimeout(retry); drop(); }, 5000);
});

function receive(message) {
  switch (message.t) {
    case "state":
      state = message;
      gone = null;
      why = "";
      paintBar();
      break;
    case "unavailable":
      // The page may open later and still never send a picture.
      why = message.unavailable;
      status(why);
      awaitPicture();
      break;
    case "gone":
      clearTimeout(pictureWait);
      gone = message.reason;
      if (message.url) state = { ...state, url: message.url };
      status(gones[message.reason] ?? "The page isn't open on the host any more.");
      break;
    case "dialog":
      // While its sheet is up the page waits on the viewer, and `status` would hide it: the wait starts again once it is answered.
      if (message.id) clearTimeout(pictureWait);
      else if (owed) awaitPicture();
      dialog(message);
      break;
    case "select":
      select(message);
      break;
    case "chooser":
      clearTimeout(pictureWait);
      chooser(message.ask, message.multiple === true);
      break;
    case "clipboard":
      taken = message.text || null;
      copying?.(message.text);
      copying = null;
      break;
    case "note":
      toast(message.text);
      break;
  }
}

let drawing = Promise.resolve();
function frame(bytes) {
  clearTimeout(pictureWait);
  owed = false;
  why = "";
  const view = new DataView(bytes);
  const width = view.getUint32(0), height = view.getUint32(4);
  drawing = drawing.then(async () => {
    const picture = await createImageBitmap(new Blob([new Uint8Array(bytes, 8)], { type: "image/jpeg" }));
    if (canvas.width !== picture.width || canvas.height !== picture.height) {
      canvas.width = picture.width;
      canvas.height = picture.height;
    }
    context.drawImage(picture, 0, 0);
    picture.close();
    shown = { width, height };
    place();
    gone = null;
    status("");
    send({ t: "ack" });
  }).catch(() => send({ t: "ack" }));
}

/** Draws the picture as large as the pane holds it: it fills the pane while this viewer's size is the page's. */
function place() {
  if (!shown) return;
  scale = Math.min(stage.clientWidth / shown.width, stage.clientHeight / shown.height) || 1;
  canvas.style.width = `${shown.width * scale}px`;
  canvas.style.height = `${shown.height * scale}px`;
  canvas.style.left = `${Math.max(0, (stage.clientWidth - shown.width * scale) / 2)}px`;
}

/** Tells the host the size to lay the page out at. A keyboard that shrinks a phone's window while it types lays nothing out anew. */
function size() {
  place();
  const width = Math.round(stage.clientWidth / zoom), height = Math.round(stage.clientHeight / zoom);
  if (width < 1 || height < 1) return;
  const [before] = asked.split("x");
  if (matchMedia("(pointer: coarse)").matches && document.activeElement === keys && asked !== "" && Number(before) === width) return;
  const next = `${width}x${height}`;
  if (next === asked) return;
  asked = next;
  send({ t: "size", w: Math.max(1, width), h: Math.max(1, height), dpr: Math.min(8, Math.max(0.25, devicePixelRatio * zoom)) });
}
let resizing = null;
new ResizeObserver(() => { place(); clearTimeout(resizing); resizing = setTimeout(size, 120); }).observe(stage);

// ---------------------------------------------------------------------------------------------------------------
// Mouse, wheel and touch

const modifiers = (event) => (event.altKey ? 1 : 0) | (event.ctrlKey ? 2 : 0) | (event.metaKey ? 4 : 0) | (event.shiftKey ? 8 : 0);
const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

/** Where in the host's page a point of this window is. */
function at(event) {
  const box = canvas.getBoundingClientRect();
  return { x: clamp((event.clientX - box.left) / scale, 0, 10_000), y: clamp((event.clientY - box.top) / scale, 0, 10_000) };
}

const names = ["left", "middle", "right"];
let buttons = 0;

function mouse(kind, point, button, clicks, mods) {
  send({ t: "mouse", kind, x: point.x, y: point.y, button, buttons, clicks: clamp(clicks, 0, 3), mods });
}

let moved = null;
function move(event) {
  const first = moved === null;
  moved = event;
  if (first) {
    requestAnimationFrame(() => {
      const last = moved;
      moved = null;
      const pressed = buttons & 1 ? "left" : buttons & 2 ? "right" : buttons & 4 ? "middle" : "none";
      if (last) mouse("move", at(last), pressed, 0, modifiers(last));
    });
  }
}

canvas.addEventListener("mousedown", (event) => {
  event.preventDefault();
  if (event.pointerType === "touch" || event.button > 2) return;
  keys.focus({ preventScroll: true });
  moved = null;
  buttons = event.buttons & 7;
  mouse("down", at(event), names[event.button], event.detail, modifiers(event));
});
window.addEventListener("mouseup", (event) => {
  if (!buttons || event.button > 2) return;
  moved = null;
  buttons = event.buttons & 7;
  mouse("up", at(event), names[event.button], event.detail, modifiers(event));
});
window.addEventListener("mousemove", (event) => { if (buttons || event.target === canvas) move(event); });
canvas.addEventListener("contextmenu", (event) => event.preventDefault());

let turned = null;
function wheel(point, dx, dy, mods) {
  if (turned) {
    turned.dx += dx;
    turned.dy += dy;
    turned.point = point;
    return;
  }
  turned = { point, dx, dy, mods };
  requestAnimationFrame(() => {
    const t = turned;
    turned = null;
    send({ t: "wheel", x: t.point.x, y: t.point.y, dx: clamp(t.dx, -100_000, 100_000), dy: clamp(t.dy, -100_000, 100_000), mods: t.mods });
  });
}
canvas.addEventListener("wheel", (event) => {
  event.preventDefault();
  const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? stage.clientHeight : 1;
  wheel(at(event), event.deltaX * unit / scale, event.deltaY * unit / scale, modifiers(event));
}, { passive: false });

// A finger: a tap is a click, a swipe scrolls, and holding still before moving drags (which is how text is selected).
let touch = null, lastTap = { time: 0, x: 0, y: 0 }, coasting = null;
const coast = () => { cancelAnimationFrame(coasting); coasting = null; };

canvas.addEventListener("touchstart", (event) => {
  event.preventDefault();
  coast();
  if (event.touches.length > 1) return end(true);
  const finger = event.touches[0];
  touch = { id: finger.identifier, x: finger.clientX, y: finger.clientY, lastX: finger.clientX, lastY: finger.clientY, time: performance.now(), vx: 0, vy: 0, kind: "tap" };
  touch.hold = setTimeout(() => {
    if (!touch || touch.kind !== "tap") return;
    touch.kind = "drag";
    navigator.vibrate?.(10);
    buttons = 1;
    mouse("down", at(finger), "left", 1, 0);
  }, 450);
}, { passive: false });

canvas.addEventListener("touchmove", (event) => {
  event.preventDefault();
  const finger = [...event.touches].find((one) => one.identifier === touch?.id);
  if (!finger) return;
  if (touch.kind === "tap" && Math.hypot(finger.clientX - touch.x, finger.clientY - touch.y) > 8) {
    touch.kind = "scroll";
    clearTimeout(touch.hold);
  }
  if (touch.kind === "drag") move({ clientX: finger.clientX, clientY: finger.clientY });
  if (touch.kind === "scroll") {
    const now = performance.now(), dt = Math.max(1, now - touch.time);
    touch.vx = (touch.lastX - finger.clientX) / dt;
    touch.vy = (touch.lastY - finger.clientY) / dt;
    wheel(at(finger), (touch.lastX - finger.clientX) / scale, (touch.lastY - finger.clientY) / scale, 0);
    touch.time = now;
  }
  touch.lastX = finger.clientX;
  touch.lastY = finger.clientY;
}, { passive: false });

function end(cancelled) {
  const done = touch;
  touch = null;
  if (!done) return;
  clearTimeout(done.hold);
  const last = { clientX: done.lastX, clientY: done.lastY };
  if (done.kind === "drag") {
    moved = null;
    buttons = 0;
    mouse("up", at(last), "left", 1, 0);
  } else if (done.kind === "scroll" && !cancelled && performance.now() - done.time < 80) {
    let { vx, vy } = done, then = performance.now();
    const point = at(last);
    const step = (now) => {
      const dt = Math.min(40, now - then);
      then = now;
      vx *= 0.95;
      vy *= 0.95;
      if (Math.hypot(vx, vy) < 0.05) return;
      wheel(point, vx * dt / scale, vy * dt / scale, 0);
      coasting = requestAnimationFrame(step);
    };
    coasting = requestAnimationFrame(step);
  } else if (done.kind === "tap" && !cancelled) {
    const point = at(last), now = performance.now();
    const again = now - lastTap.time < 350 && Math.hypot(done.x - lastTap.x, done.y - lastTap.y) < 24;
    lastTap = { time: again ? 0 : now, x: done.x, y: done.y };
    mouse("move", point, "none", 0, 0);
    buttons = 1;
    mouse("down", point, "left", again ? 2 : 1, 0);
    buttons = 0;
    mouse("up", point, "left", again ? 2 : 1, 0);
    // A phone raises its keyboard only now, as the finger lifts.
    const field = state.fields?.some(([x, y, w, h]) => point.x >= x && point.x <= x + w && point.y >= y && point.y <= y + h);
    if (field) type(); else keys.blur();
  }
}
canvas.addEventListener("touchend", (event) => { event.preventDefault(); if (![...event.touches].some((one) => one.identifier === touch?.id)) end(false); }, { passive: false });
canvas.addEventListener("touchcancel", () => end(true));

// ---------------------------------------------------------------------------------------------------------------
// The keyboard and the clipboard

function type() {
  refill();
  keys.focus({ preventScroll: true });
}

function refill() {
  keys.value = filler;
  keys.setSelectionRange(1, 1);
}

/** The keys that are down on the host's page, by `code`. */
const held = new Map();

function key(kind, event) {
  send({ t: "key", kind, key: event.key.slice(0, 32), code: (event.code ?? "").slice(0, 32), keyCode: clamp(event.keyCode | 0, 0, 255), text: event.key.length === 1 ? event.key : "", mods: modifiers(event) });
}

/** A key pressed and released that no keyboard event of this window's said. */
function press(name, code, keyCode, mods = 0) {
  for (const kind of ["down", "up"]) send({ t: "key", kind, key: name, code, keyCode, text: "", mods });
}

keys.addEventListener("keydown", (event) => {
  // A phone's keyboard and an input method say nothing useful here: what they type arrives as input.
  if (event.isComposing || event.keyCode === 229 || event.key === "Unidentified" || event.key === "Dead") return;
  const command = event.metaKey || (!apple && event.ctrlKey);
  // This machine's copy, cut and paste: left to the browser, which gives the events below.
  if (command && ["c", "x", "v"].includes(event.key.toLowerCase())) return;
  event.preventDefault();
  held.set(event.code, true);
  key("down", event);
});
keys.addEventListener("keyup", (event) => {
  if (!held.delete(event.code)) return;
  event.preventDefault();
  key("up", event);
});

keys.addEventListener("compositionend", (event) => {
  if (event.data) send({ t: "text", text: event.data });
  refill();
});
keys.addEventListener("input", (event) => {
  if (event.isComposing) return;
  if (event.inputType === "deleteContentBackward") press("Backspace", "Backspace", 8);
  else if (event.inputType === "insertLineBreak" || event.inputType === "insertParagraph") press("Enter", "Enter", 13);
  else {
    const typed = keys.value.replaceAll(filler, "");
    if (typed) send({ t: "text", text: typed });
  }
  refill();
});

/** A paste goes in pieces the channel takes. */
function paste(text) {
  for (let from = 0; from < text.length; from += 50_000) send({ t: "text", text: text.slice(from, from + 50_000) });
}

document.addEventListener("paste", (event) => {
  if (event.target !== keys) return;
  event.preventDefault();
  const text = event.clipboardData?.getData("text/plain") ?? "";
  if (text) paste(text);
  else if (event.clipboardData?.files.length) toast("Only text can be pasted into a shared page.");
});

/** Asks the host for what its page has selected and puts it on this machine's clipboard. */
function copy(cut) {
  taken = null;
  const text = new Promise((resolve) => {
    copying = resolve;
    send({ t: "copy", cut });
  });
  // A browser that allows the write only within the press is given the promise at once. On a Mac the app takes the text (`state()`), so a refusal here is nothing.
  const blob = text.then((value) => {
    if (!value) throw new Error("nothing selected");
    return new Blob([value], { type: "text/plain" });
  });
  if (navigator.clipboard?.write && window.ClipboardItem) navigator.clipboard.write([new ClipboardItem({ "text/plain": blob })]).then(() => { if (bar) toast("Copied"); }, () => {});
  else blob.catch(() => {});
}
for (const name of ["copy", "cut"]) {
  document.addEventListener(name, (event) => {
    if (event.target !== keys) return;
    event.preventDefault();
    copy(name === "cut");
  });
}

// ---------------------------------------------------------------------------------------------------------------
// What the page asks: its dialogs, a menu's choices, a file

let dialogID = null;
function dialog(message) {
  dialogID = message.id ?? null;
  $("dialog").hidden = dialogID === null;
  if (dialogID === null) return;
  $("dialog-title").textContent = message.title;
  $("dialog-message").textContent = message.message;
  $("dialog-value").hidden = message.kind !== "prompt";
  $("dialog-value").value = message.value ?? "";
  $("dialog-cancel").hidden = message.kind === "alert";
  if (message.kind === "prompt") $("dialog-value").focus();
}
function answer(accept) {
  if (dialogID === null) return;
  send({ t: "dialog", id: dialogID, accept, text: $("dialog-value").value });
  $("dialog").hidden = true;
  keys.focus({ preventScroll: true });
}
$("dialog-form").addEventListener("submit", (event) => { event.preventDefault(); answer(true); });
$("dialog-cancel").addEventListener("click", () => answer(false));

function closeSelect() {
  $("select").hidden = true;
  keys.focus({ preventScroll: true });
}
function select(message) {
  let group = "";
  $("options").replaceChildren(...message.options.flatMap((option, index) => {
    const choice = document.createElement("button");
    choice.type = "button";
    choice.textContent = option.label || "\u00a0";
    choice.disabled = option.disabled;
    choice.setAttribute("aria-pressed", String(index === message.selected));
    choice.addEventListener("click", () => { send({ t: "select", index }); closeSelect(); });
    if (option.group === group) return [choice];
    group = option.group;
    const heading = document.createElement("div");
    heading.className = "group";
    heading.textContent = group;
    return [heading, choice];
  }));
  keys.blur();
  $("select").hidden = false;
  $("options").querySelector("[aria-pressed=true]")?.scrollIntoView({ block: "nearest" });
}
$("select-cancel").addEventListener("click", closeSelect);

/** Which of the page's questions for a file the sheet is showing: a send for an earlier one stops. */
let ask = 0;
function chooser(number, multiple) {
  ask = number;
  $("files").value = "";
  $("files").multiple = multiple;
  $("files").hidden = false;
  $("chooser-text").textContent = multiple ? "The page asks for files." : "The page asks for a file.";
  $("chooser").hidden = false;
}

const pieceBytes = 192 << 10;
const base64 = (bytes) => {
  let text = "";
  for (let from = 0; from < bytes.length; from += 0x8000) text += String.fromCharCode(...bytes.subarray(from, from + 0x8000));
  return btoa(text);
};

$("files").addEventListener("change", async () => {
  const files = [...$("files").files];
  if (files.length === 0) return;
  if (files.length > 20 || files.reduce((sum, file) => sum + file.size, 0) > 200_000_000) return toast("At most 20 files and 200 MB can be sent to a shared page.");
  $("files").hidden = true;
  const upload = socket;
  const answering = ask;
  for (const file of files) {
    for (let from = 0; from === 0 || from < file.size; from += pieceBytes) {
      const piece = new Uint8Array(await file.slice(from, from + pieceBytes).arrayBuffer());
      while (socket?.bufferedAmount > 1 << 20) await new Promise((resolve) => setTimeout(resolve, 20));
      // Cancelled, asked again, or the channel went: nothing is uploaded in part.
      if (socket !== upload || ask !== answering || $("chooser").hidden) return;
      send({ t: "file", ask: answering, name: file.name.slice(-200), data: base64(piece), start: from === 0 });
      $("chooser-text").textContent = `Sending ${file.name}…`;
    }
  }
  send({ t: "files", ask: answering, cancel: false });
  $("chooser").hidden = true;
});
$("chooser-cancel").addEventListener("click", () => {
  send({ t: "files", ask, cancel: true });
  $("chooser").hidden = true;
});

// ---------------------------------------------------------------------------------------------------------------
// The bar: the phone's here, the Mac's in the app

function paintBar() {
  if (!bar) return;
  if (document.activeElement !== $("address")) $("address").value = state.url;
  $("back").disabled = !state.back;
  $("forward").disabled = !state.forward;
  if (/^https?:\/\//.test(state.url)) $("own").href = state.url;
  else $("own").removeAttribute("href");
}

/** What the Mac's address bar does to the host's page. */
function command(name, argument = "") {
  if (name === "navigate") send({ t: "navigate", url: argument });
  else if (name === "back" || name === "forward" || name === "reload") send({ t: name });
  else if (name === "selectAll") press("a", "KeyA", 65, 4);
  else if (name === "undo") press("z", "KeyZ", 90, 4);
  else if (name === "redo") press("z", "KeyZ", 90, 12);
}

window.varnickShared = {
  state() {
    const clipboard = taken;
    taken = null;
    return { url: state.url, title: state.title, back: state.back, forward: state.forward, gone, ...(clipboard ? { clipboard } : {}) };
  },
  command,
  zoom(value) {
    if (value === zoom || !(value > 0)) return;
    zoom = value;
    size();
  },
};

if (bar) {
  $("bar").hidden = false;
  $("go").addEventListener("submit", (event) => {
    event.preventDefault();
    const typed = $("address").value.trim();
    if (typed) command("navigate", typed);
    $("address").blur();
  });
  for (const name of ["back", "forward", "reload"]) $(name).addEventListener("click", () => command(name));
  $("keyboard").addEventListener("click", () => (document.activeElement === keys ? keys.blur() : type()));
  $("copy").addEventListener("click", () => copy(false));
  $("paste").addEventListener("click", async () => {
    try { paste(await navigator.clipboard.readText()); } catch { toast("This browser didn't give the clipboard."); }
  });
}

refill();
connect();
