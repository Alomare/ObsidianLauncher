// Appearance settings applied to the page: theme, UI scale, text size, folder tint, animations.
import type { AppSettings } from "./types";

export const TEXT_SIZES = { small: 0.9, normal: 1, large: 1.15, larger: 1.3 } as const;

const query = (q: string) => (typeof matchMedia === "function" ? matchMedia(q) : null);
export const osReducesMotion = () => !!query("(prefers-reduced-motion: reduce)")?.matches;

/** A handheld: gamescope (StatusBar learns it from `frameless`) or a touch screen as the main pointer.
 *  Animations start off there: under FEX on DroidDeck the war screens idled at 235 % CPU with them on, 4 % off. */
let handheld = false;
export const setHandheld = (on: boolean) => { handheld = on; };
export const onHandheld = () => handheld || !!query("(pointer: coarse)")?.matches;
export const systemReducesMotion = () => osReducesMotion() || onHandheld();

/** Animations on unless switched off, or, with no choice made, unless the system reduces motion or it is a handheld. */
export const motionOn = (choice: boolean | null, reduced: boolean) => choice ?? !reduced;

export function applyAppearance(s: AppSettings, root: HTMLElement = document.documentElement, reduced = systemReducesMotion()) {
  root.dataset.theme = s.theme;
  root.dataset.motion = motionOn(s.motion, reduced) ? "on" : "off";
  root.style.setProperty("--scale", String(s.scale / 100));
  root.style.setProperty("--text", String(TEXT_SIZES[s.text]));
  root.dataset.text = s.text; // for the few width rules that must follow the text size (styles.css)
  root.style.setProperty("--ft", String((s.folderTint ?? 70) / 100));
}
