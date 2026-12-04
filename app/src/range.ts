import type { PointerEvent } from "react";

/** The value under the pointer on a range input, so a tap on the track jumps there: WebKitGTK under a
    touch screen (DroidDeck) moves the thumb only by dragging. Snapped to the step, within min and max. */
export function rangeAt(e: PointerEvent<HTMLInputElement>): number | null {
  if (e.button !== 0) return null;
  const el = e.currentTarget;
  const min = Number(el.min), max = Number(el.max);
  if (!Number.isFinite(min) || !Number.isFinite(max) || max <= min) return null;
  const r = el.getBoundingClientRect();
  // The thumb is 0.6rem wide (styles.css): its centre runs from half of it to the width less half.
  const thumb = 0.6 * (parseFloat(getComputedStyle(document.documentElement).fontSize) || 16);
  const span = r.width - thumb;
  if (span <= 0) return null;
  const f = Math.min(1, Math.max(0, (e.clientX - r.left - thumb / 2) / span));
  let n = min + f * (max - min);
  const step = Number(el.step);
  if (Number.isFinite(step) && step > 0) n = min + Math.round((n - min) / step) * step;
  return Math.min(max, Math.max(min, Number(n.toFixed(6))));
}
