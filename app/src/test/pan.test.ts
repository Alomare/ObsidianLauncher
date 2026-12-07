import { describe, expect, it } from "vitest";
import { HOLD_MS, installPan, isPan } from "../pan";

describe("drag to scroll on a handheld", () => {
  it("tells a swipe from a held drag", () => {
    expect(isPan(0, 3, 50, false)).toBe(false);
    expect(isPan(0, 20, 50, false)).toBe(true);
    expect(isPan(0, 20, 50, true)).toBe(true);
    expect(isPan(0, 20, HOLD_MS + 10, true)).toBe(false);
    expect(isPan(0, 20, HOLD_MS + 10, false)).toBe(true);
  });

  it("scrolls the list under a swipe and drops the click that ends it", () => {
    installPan(() => true);
    const list = document.createElement("div");
    list.style.overflowY = "auto";
    const row = document.createElement("div");
    list.append(row);
    document.body.append(list);
    Object.defineProperty(list, "scrollHeight", { value: 1000 });
    Object.defineProperty(list, "clientHeight", { value: 100 });
    let top = 0;
    list.scrollBy = ((o: ScrollToOptions) => { top += o.top ?? 0; }) as typeof list.scrollBy;
    let clicks = 0;
    row.addEventListener("click", () => clicks++);

    // jsdom has no PointerEvent: a mouse event with a pointer id stands in.
    const at = (type: string, y: number) => row.dispatchEvent(Object.assign(new MouseEvent(type, { bubbles: true, button: 0, clientX: 10, clientY: y }), { pointerId: 1 }));
    at("pointerdown", 200);
    at("pointermove", 180);
    at("pointermove", 150);
    at("pointerup", 150);
    row.click();
    expect(top).toBe(50);
    expect(clicks).toBe(0);

    at("pointerdown", 200);
    at("pointerup", 200);
    row.click();
    expect(clicks).toBe(1);

    // A pen that sends mouse events alongside the pointer ones, or only mouse events.
    at("pointerdown", 300);
    at("mousedown", 300);
    at("pointermove", 280);
    at("mousemove", 280);
    at("mousemove", 260);
    at("pointerup", 260);
    at("mouseup", 260);
    row.click();
    expect(top).toBe(90);
    expect(clicks).toBe(1);
    list.remove();
  });
});
