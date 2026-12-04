import { describe, expect, it } from "vitest";
import { applyAppearance, motionOn, setHandheld, systemReducesMotion } from "../theme";
import type { AppSettings } from "../types";

const base: AppSettings = { theme: "light", scale: 125, text: "large", folderTint: 70, motion: null, language: null, updates: "prompt", gameDir: null, askVanillaPlay: true, padGlyphs: "auto", padSpeed: 100, warBackup: true };

describe("applyAppearance", () => {
  it("sets_attributes_and_scale", () => {
    const root = document.createElement("html");
    applyAppearance(base, root, false);
    expect([root.dataset.theme, root.dataset.motion]).toEqual(["light", "on"]);
    expect(root.style.getPropertyValue("--scale")).toBe("1.25");
    expect(root.style.getPropertyValue("--text")).toBe("1.15");
    expect(root.style.getPropertyValue("--ft")).toBe("0.7");
  });
  it("motion_null_follows_reduced_motion", () => {
    expect(motionOn(null, true)).toBe(false);
    expect(motionOn(null, false)).toBe(true);
    expect(motionOn(true, true)).toBe(true);
    const root = document.createElement("html");
    applyAppearance({ ...base, motion: false }, root, false);
    expect(root.dataset.motion).toBe("off");
  });
  it("handheld_starts_with_animations_off_unless_chosen", () => {
    setHandheld(true);
    try {
      expect(systemReducesMotion()).toBe(true);
      const root = document.createElement("html");
      applyAppearance(base, root);
      expect(root.dataset.motion).toBe("off");
      applyAppearance({ ...base, motion: true }, root);
      expect(root.dataset.motion).toBe("on");
    } finally {
      setHandheld(false);
    }
  });
});
