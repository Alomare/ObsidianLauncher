// Drag to scroll on a handheld. DroidDeck's touch screen reaches WebKitGTK as a mouse, so a swipe is a
// mouse drag: it scrolled nothing, and on the Mods list it moved mods (issue #5). On a handheld a drag
// scrolls the list under it, and the click that ends it is dropped. Rows marked `data-hold-drag` keep
// their own drag, which starts only after the pointer is held still for HOLD_MS; a swipe sooner scrolls.
// A pen on DroidDeck's desktop sent no pointer moves, so mouse and touch events drive the pan too:
// whichever arrive, each move scrolls by the distance from the last one, so repeats add nothing.
import { scrollerAt } from "./pad/pad";

export const HOLD_MS = 350;
export const PAN_PX = 8;

/** Elements a drag works on, not scrolls: fields, sliders, split bars, the colour picker. */
const OWN_DRAG = "input, textarea, select, [contenteditable], .split, .picker-area, .picker-hue, [data-no-pan]";

type Pan = { x0: number; y0: number; x: number; y: number; at: number; scroller: Element | null; hold: boolean; on: boolean };

let pan: Pan | null = null;
let swallow = false;
let installed = false;

/** Whether the pointer moved far enough, soon enough, to be a scroll rather than a held drag. */
export const isPan = (dx: number, dy: number, ms: number, hold: boolean) =>
  Math.hypot(dx, dy) >= PAN_PX && (!hold || ms < HOLD_MS);

export function installPan(active: () => boolean) {
  if (installed) return;
  installed = true;

  const start = (target: EventTarget | null, x: number, y: number, at: number) => {
    if (pan && at - pan.at < 100) return; // the same press, seen again as a mouse or touch event
    swallow = false;
    if (!active() || !(target instanceof Element) || target.closest(OWN_DRAG)) return;
    pan = { x0: x, y0: y, x, y, at, scroller: scrollerAt(target), hold: !!target.closest("[data-hold-drag]"), on: false };
  };
  const move = (x: number, y: number, at: number) => {
    const p = pan;
    if (!p) return;
    if (!p.on) {
      if (!isPan(x - p.x0, y - p.y0, at - p.at, p.hold)) {
        if (p.hold && at - p.at >= HOLD_MS) pan = null; // held: the row drags
        return;
      }
      p.on = true;
    }
    p.scroller?.scrollBy({ left: p.x - x, top: p.y - y });
    p.x = x;
    p.y = y;
  };
  const end = (cancelled: boolean) => {
    if (!pan) return;
    swallow = pan.on && !cancelled;
    pan = null;
  };

  const opts = { capture: true, passive: true };
  window.addEventListener("pointerdown", (e) => { if (e.button === 0) start(e.target, e.clientX, e.clientY, e.timeStamp); }, opts);
  window.addEventListener("mousedown", (e) => { if (e.button === 0) start(e.target, e.clientX, e.clientY, e.timeStamp); }, opts);
  window.addEventListener("touchstart", (e) => { const t = e.touches[0]; if (t && e.touches.length === 1) start(e.target, t.clientX, t.clientY, e.timeStamp); }, opts);
  window.addEventListener("pointermove", (e) => move(e.clientX, e.clientY, e.timeStamp), opts);
  window.addEventListener("mousemove", (e) => move(e.clientX, e.clientY, e.timeStamp), opts);
  window.addEventListener("touchmove", (e) => { const t = e.touches[0]; if (t) move(t.clientX, t.clientY, e.timeStamp); }, opts);
  window.addEventListener("pointerup", () => end(false), opts);
  window.addEventListener("mouseup", () => end(false), opts);
  window.addEventListener("touchend", () => end(false), opts);
  // The browser took the gesture (a native touch scroll): it scrolls, so this pan stops.
  window.addEventListener("pointercancel", () => end(true), opts);
  window.addEventListener("touchcancel", () => end(true), opts);
  window.addEventListener("click", (e) => {
    if (!swallow) return;
    swallow = false;
    e.preventDefault();
    e.stopPropagation();
  }, true);
}
