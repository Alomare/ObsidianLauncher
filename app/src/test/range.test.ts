// A tap on a slider track jumps to the value under it, snapped to the step.
import { describe, expect, it } from "vitest";
import type { PointerEvent } from "react";
import { rangeAt } from "../range";

function tap(x: number, attrs: { min: string; max: string; step: string }, button = 0) {
  const el = document.createElement("input");
  el.type = "range";
  Object.assign(el, attrs);
  el.getBoundingClientRect = () => ({ left: 100, width: 109.6, top: 0, height: 20, right: 209.6, bottom: 20, x: 100, y: 0, toJSON: () => ({}) });
  return rangeAt({ button, clientX: x, currentTarget: el } as unknown as PointerEvent<HTMLInputElement>);
}

describe("rangeAt", () => {
  // 16 px root: the thumb is 9.6 px, so the centre runs over 100 px from x = 104.8.
  it("maps the track to min..max and snaps to the step", () => {
    const a = { min: "5", max: "100", step: "5" };
    expect(tap(104.8, a)).toBe(5);
    expect(tap(204.8, a)).toBe(100);
    expect(tap(154.8, a)).toBe(55);
    expect(tap(90, a)).toBe(5);
    expect(tap(300, a)).toBe(100);
  });
  it("keeps fractions with step any, and ignores other buttons", () => {
    expect(tap(129.8, { min: "0", max: "1", step: "any" })).toBe(0.25);
    expect(tap(129.8, { min: "0", max: "1", step: "any" }, 2)).toBeNull();
  });
});
