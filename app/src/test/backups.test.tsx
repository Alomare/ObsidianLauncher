// Commander war backups: without gist access the dialog asks for it; with it, the backups list, Restore
// hands the backup text over (only where the war list can import it), and the trash removes one.
import { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Account } from "../github";

const invoke = vi.hoisted(() => vi.fn());
vi.mock("@tauri-apps/api/core", () => ({ invoke, convertFileSrc: (p: string) => p }));
vi.mock("../opener", () => ({ openUrl: vi.fn(() => Promise.resolve()) }));
const { BackupsDialog } = await import("../commander/Backups");
const { startGitHub } = await import("../github");

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const BACKUPS = [
  { id: "aaa", name: "First War", backedUp: "2026-12-03T10:00:00Z", warTime: 12.4, season: 3 },
  { id: "bbb", name: "Second War", backedUp: "2026-12-02T10:00:00Z", warTime: 1, season: 1 },
];

let root: Root | undefined;
afterEach(() => {
  act(() => root?.unmount());
  document.body.replaceChildren();
});

async function mount(node: React.ReactNode) {
  const host = document.createElement("div");
  document.body.append(host);
  root = createRoot(host);
  await act(async () => root!.render(node));
  return document.body;
}

async function signIn(scopes: string[]) {
  const account: Account = { login: "octo", avatar: null, scopes, syncGist: null };
  invoke.mockImplementation(async (cmd: string, args?: { id?: string }) => {
    if (cmd === "github_account" || cmd === "github_verify") return account;
    if (cmd === "github_reports" || cmd === "github_reports_refresh") return [];
    if (cmd === "commander_backups") return BACKUPS;
    if (cmd === "commander_backup_read") return `{"war":{"id":"${args?.id}"}}`;
    if (cmd === "commander_backup_remove") return BACKUPS.filter((b) => b.id !== args?.id);
    return undefined;
  });
  await act(async () => { await startGitHub(); });
}

const button = (host: HTMLElement, text: string) => [...host.querySelectorAll("button")].find((b) => b.textContent === text);

describe("War backups", () => {
  it("asks for gist access first", async () => {
    await signIn(["public_repo"]);
    const host = await mount(<BackupsDialog canRestore onRestore={() => {}} onClose={() => {}} />);
    expect(host.querySelector(".cmd-backups .lead")?.textContent).toContain("need access to gists");
    expect(host.querySelector(".cmd-backup")).toBeNull();
    expect(invoke).not.toHaveBeenCalledWith("commander_backups", undefined);
  });

  it("lists the backups, restores one and removes one", async () => {
    await signIn(["gist"]);
    const restored = vi.fn();
    const host = await mount(<BackupsDialog canRestore onRestore={restored} onClose={() => {}} />);
    const rows = host.querySelectorAll(".cmd-backup");
    expect(rows.length).toBe(2);
    expect(rows[0].querySelector(".name")?.textContent).toBe("First War");
    expect(rows[0].querySelector(".muted")?.textContent).toMatch(/^Season 3, 12 h of war, backed up /);

    await act(async () => { button(rows[0] as HTMLElement, "Restore")!.click(); });
    expect(restored).toHaveBeenCalledWith('{"war":{"id":"aaa"}}', "First War");

    await act(async () => { (rows[1].querySelector("button.bare") as HTMLButtonElement).click(); });
    expect(invoke).toHaveBeenCalledWith("commander_backup_remove", { id: "bbb" });
    expect(host.querySelectorAll(".cmd-backup").length).toBe(1);
  });

  it("keeps Restore off where the war list can't import", async () => {
    await signIn(["gist"]);
    const host = await mount(<BackupsDialog canRestore={false} onRestore={() => {}} onClose={() => {}} />);
    expect(button(host.querySelector(".cmd-backup") as HTMLElement, "Restore")!.disabled).toBe(true);
  });
});
