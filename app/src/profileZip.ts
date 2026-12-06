// Sharing a profile as a ZIP: the load order, folders, options, keys and image, with the files of
// every enabled mod. Importing adds it as a new profile and installs the mods it carries.
import { downloadDir, homeDir, join } from "@tauri-apps/api/path";
import { open, save } from "@tauri-apps/plugin-dialog";
import { call, errorText, setSnapshot } from "./api";
import { withTask } from "./busy";
import { t, tn } from "./i18n";
import { notify } from "./notices";
import type { Snapshot } from "./types";

const filters = () => [{ name: t("app.profiles.zipFilter"), extensions: ["zip"] }];

/** Downloads, else the home folder: without a folder the dialog opens where the app runs, which in an
 *  unpacked AppImage is a folder inside the app (issue #5). */
async function startFolder() {
  for (const dir of [downloadDir, homeDir]) {
    try {
      return await dir();
    } catch {
      // No such folder on this system: try the next one.
    }
  }
  return null;
}

/** One `.zip` at the end: some dialogs add it to a name that already has it. */
export const zipName = (path: string) => path.replace(/(\.zip)+$/i, "") + ".zip";

/** The save dialog for a ZIP named `name`, starting in Downloads; the path with one `.zip`, or null. */
export async function saveZip(name: string, filter: string) {
  const folder = await startFolder();
  const file = `${name}.zip`;
  const picked = await save({ defaultPath: folder ? await join(folder, file) : file, filters: [{ name: filter, extensions: ["zip"] }] });
  return picked ? zipName(picked) : null;
}

export async function exportProfile(name: string) {
  const dest = await saveZip(name, t("app.profiles.zipFilter"));
  if (!dest) return;
  try {
    const n = await withTask(t("app.task.export_profile", name), () => call<number>("export_profile", { name, dest }), true);
    notify("info", tn("app.profiles.exported", n, name, n));
  } catch (e) {
    notify("error", errorText(e));
  }
}

type Imported = { snapshot: Snapshot; imported: { name: string; installed: string[]; kept: string[]; guardrails: string[] } };

export async function importProfile() {
  const path = await open({ filters: filters() });
  if (typeof path !== "string") return;
  try {
    const r = await withTask(t("app.task.import_profile"), () => call<Imported>("import_profile", { path }), true);
    setSnapshot(r.snapshot);
    const n = r.imported.installed.length;
    notify("info", tn("app.profiles.imported", n, r.imported.name, n));
    // The guardrails come along with a profile, so the player hears which ones are on.
    const guards = r.imported.guardrails.map((g) => t(g === "freeze_progress" ? "app.guardrails.freeze" : "app.guardrails.achievements"));
    if (guards.length > 0) notify("info", t("app.profiles.importedGuardrails", r.imported.name, guards.join(", ")));
  } catch (e) {
    notify("error", errorText(e));
  }
}
