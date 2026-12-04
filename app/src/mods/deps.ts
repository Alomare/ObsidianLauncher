// What a mod needs and what needs it, for the Dependencies tab. Only direct links: each row opens
// the next mod.
import type { ModRow } from "../types";

export type Dep = { id: string; state: "on" | "off" | "missing" };

export function dependencies(mod: ModRow, mods: ModRow[]): { needs: Dep[]; neededBy: Dep[] } {
  const on = new Map(mods.map((m) => [m.id, m.on]));
  const state = (id: string): Dep["state"] => (!on.has(id) ? "missing" : on.get(id) ? "on" : "off");
  return {
    needs: mod.requires.map((id) => ({ id, state: state(id) })),
    neededBy: mods.filter((m) => m.requires.includes(mod.id)).map((m) => ({ id: m.id, state: state(m.id) })),
  };
}

/** The requirements a mod lacks: those not in the library, and while the mod is on, those that are off.
 *  The mod still deploys and starts without them. */
export function unmet(mod: ModRow, on: ReadonlyMap<string, boolean>): string[] {
  return mod.requires.filter((id) => !on.has(id) || (mod.on && !on.get(id)));
}
