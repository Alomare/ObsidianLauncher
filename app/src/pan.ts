// Drag to scroll on a handheld. DroidDeck's touch screen reaches WebKitGTK as a mouse, so a swipe is a
// mouse drag: it scrolled nothing, and on the Mods list it moved mods (issue #5). On a handheld a drag
// scrolls the list under it, and the click that ends it is dropped. Rows marked `data-hold-drag` keep
// their own drag, which starts only after the pointer is held still for HOLD_MS; a swipe sooner scrolls.
import { scrollerAt } from "./pad/pad";

export const HOLD_MS = 350;
export const PAN_PX = 8;

/** Elements a drag works on, not scrolls: fields, sliders, split bars, the colour picker. */
const OWN_DRAG = "input, textarea, select, [contenteditable], .split, .picker-area, .picker-hue, [data-no-pan]";

type Pan = { id: number; x: number; y: number; at: number; scroller: Element | null; hold: boolean; on: boolean };

let pan: Pan | null = null;
let swallow = false;
let installed = false;

/** Whether the pointer moved far enough, soon enough, to be a scroll rather than a held drag. */
export const isPan = (dx: number, dy: number, ms: number, hold: boolean) =>
  Math.hypot(dx, dy) >= PAN_PX && (!hold || ms < HOLD_MS);

export function installPan(active: () => boolean) {
  if (installed) return;
  installed = true;
  window.addEventListener("pointerdown", (e) => {
    pan = null;
    if (!active() || e.button !== 0 || !(e.target instanceof Element) || e.target.closest(OWN_DRAG)) return;
    pan = { id: e.pointerId, x: e.clientX, y: e.clientY, at: e.timeStamp, scroller: scrollerAt(e.target), hold: !!e.target.closest("[data-hold-drag]"), on: false };
  }, true);
  window.addEventListener("pointermove", (e) => {
    const p = pan;
    if (!p || e.pointerId !== p.id) return;
    if (!p.on) {
      if (!isPan(e.clientX - p.x, e.clientY - p.y, e.timeStamp - p.at, p.hold)) {
        if (p.hold && e.timeStamp - p.at >= HOLD_MS) pan = null; // held: the row drags
        return;
      }
      p.on = true;
    }
    p.scroller?.scrollBy({ left: p.x - e.clientX, top: p.y - e.clientY });
    p.x = e.clientX;
    p.y = e.clientY;
  }, true);
  const end = (e: PointerEvent) => {
    if (pan && e.pointerId === pan.id) {
      swallow = pan.on && e.type === "pointerup";
      pan = null;
    }
  };
  window.addEventListener("pointerup", end, true);
  window.addEventListener("pointercancel", end, true);
  window.addEventListener("click", (e) => {
    if (!swallow) return;
    swallow = false;
    e.preventDefault();
    e.stopPropagation();
  }, true);
  // A click that never comes (released off any element) must not eat the next one.
  window.addEventListener("pointerdown", () => { swallow = false; }, true);
}
