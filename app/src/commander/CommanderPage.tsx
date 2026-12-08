// The Commander tab: custom Galactic Wars (ObsidianCommander, docs/spec-m1.md). Obsidian keeps the
// frame: installing the package, the wars this PC plays, LAN join, and Import and New War for a package
// that takes them from Obsidian, in a row at the top of the war list.
// Which war the next launch plays is the Play button's choice (choices.ts, PlayChoice.tsx).
// The package server serves the war screens, shown here in a frame; LAN war screens
// come read-only from the PC that hosts it. The frame talks to Obsidian only through the messages
// in section 6 of the spec, and only from the frame window.
import { open } from "@tauri-apps/plugin-dialog";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { call, errorText, setSnapshot } from "../api";
import { isLocked, withTask } from "../busy";
import { Confirm } from "../Confirm";
import { ContextMenu } from "../ContextMenu";
import { t, tn } from "../i18n";
import { CheckIcon, CloseIcon, HistoryIcon, ImportIcon, PlusIcon, TrashIcon, UpdateIcon } from "../Icons";
import { notify } from "../notices";
import { useLayer } from "../Modal";
import type { Snapshot } from "../types";
import { BackupsDialog } from "./Backups";
import { reloadChoices, useChoices } from "./choices";
import { FirewallDialog, useFirewall } from "./firewall";
import { PackageIcon, ThisPcIcon, WallIcon } from "./icons";
import "./commander.css";
import { PadGlyph } from "../pad/PadGlyph";

/** What Commander keeps on this PC, for Remove All Commander Data (`commander_footprint`). */
type Footprint = { package: string | null; hosted: number; joined: number; saves: { id: string; name: string }[]; namesFile: boolean; firewallRules: number; bytes: number };
type WipeReport = { removedSaves: number; keptSaves: string[]; firewall: { kind: "notAsked" | "none" | "removed" | "declined" | "failed"; count?: number; message?: string } };
const hasData = (f: Footprint | null) => !!f && (f.package != null || f.hosted > 0 || f.joined > 0 || f.saves.length > 0 || f.namesFile || f.firewallRules > 0 || f.bytes > 0);

type WarHost = "local" | "lan";
type WarRef = { id: string; name: string; host: WarHost; base?: string; save?: string; computer?: string; key?: string };
type Installed = { version: string; protocol: number; server: string; ui: string };
type ServerInfo = { port: number; token: string };
export type CommanderView = { protocol: number; installed: Installed | null; wars: WarRef[]; playing: string | null; server: ServerInfo | null; names: [string, string][] };
type Done = { commander: CommanderView; snapshot: Snapshot };
type Found = { war: string; name: string; model: string; season: number; base: string; computer: string; players: number; version: string; key?: string; ownSaveOnly?: boolean; allowAchievements?: boolean };
type Pick = { id: string; name: string; host: WarHost; base?: string; computer?: string; model?: "enhanced"; key?: string; ownSaveOnly?: boolean; allowAchievements?: boolean };

/** An Enhanced war plays through the Enhanced War Client mod. Any other model, the archived Evolved
 *  one included, plays as a Vanilla war. */
const knownModel = (m: unknown) => (m === "enhanced" ? "enhanced" as const : undefined);

/** What the frame shows: the server on this PC, or one LAN war. */
type Source = { kind: "local" } | { kind: "lan"; war: WarRef };

const sameSource = (a: Source, b: Source) => a.kind === b.kind && (a.kind === "local" || (b.kind === "lan" && a.war.id === b.war.id));

/** The screen the frame shows, as a package that says so reports it (`commander:view`). */
type FramePage = "list" | "create" | "war";

/** `home` counts the clicks on the Commander tab while it is open: each one goes back to the war list. */
type Props = { snap: Snapshot; visible: boolean; onPlay: () => void; home: number };

/** The newer package version found once per run of the app, so the check costs one look at GitHub. */
let packageChecked: Promise<string | null> | null = null;

export function CommanderPage({ snap, visible, onPlay, home }: Props) {
  const [view, setView] = useState<CommanderView | null>(null);
  const [source, setSource] = useState<Source | null>(null);
  const [frameUrl, setFrameUrl] = useState<string | null>(null);
  // A new key loads the frame again, on the war list: for packages that don't take `obsidian:home`.
  const [frameKey, setFrameKey] = useState(0);
  const [page, setPage] = useState<FramePage | null>(null);
  // The frame takes Import and New War from the bar (`tools: 1` in its ready and view messages).
  const [tools, setTools] = useState(false);
  const [newer, setNewer] = useState<string | null>(null);
  const choices = useChoices();
  const [starting, setStarting] = useState(false);
  // The server on this PC failed to start; `retry` counts the tries the player asked for.
  const [failed, setFailed] = useState(false);
  const [retry, setRetry] = useState(0);
  const [menu, setMenu] = useState<{ x: number; y: number; opener: HTMLElement } | null>(null);
  // One dialog at a time: the question to uninstall or wipe, the LAN join, or the firewall. Only the
  // join dialog opens the firewall one over itself (the Allow button), and closing that one goes back.
  type Overlay = { kind: "remove" } | { kind: "wipe" } | { kind: "backups" } | { kind: "join"; firewall: boolean } | { kind: "firewall" } | null;
  const [overlay, setOverlay] = useState<Overlay>(null);
  const ask = overlay?.kind === "remove" || overlay?.kind === "wipe" ? overlay.kind : null;
  const joining = overlay?.kind === "join";
  const backups = overlay?.kind === "backups";
  const askFirewall = overlay?.kind === "firewall" || (overlay?.kind === "join" && overlay.firewall);
  const setAsk = (v: "remove" | "wipe" | null) => setOverlay((o) => (v ? { kind: v } : o?.kind === "remove" || o?.kind === "wipe" ? null : o));
  const setJoining = (on: boolean) => setOverlay((o) => (on ? { kind: "join", firewall: false } : o?.kind === "join" ? null : o));
  const setAskFirewall = (on: boolean) => setOverlay((o) => {
    if (o?.kind === "join") return { ...o, firewall: on };
    return on ? { kind: "firewall" } : o?.kind === "firewall" ? null : o;
  });
  const { fw, refresh: refreshFirewall, blocked } = useFirewall();
  const [footprint, setFootprint] = useState<Footprint | null>(null);
  const frame = useRef<HTMLIFrameElement>(null);
  const running = snap.game === "running";

  const load = useCallback(async () => {
    try { setView(await call<CommanderView>("commander_state")); } catch (e) { notify("error", errorText(e)); }
  }, []);
  useEffect(() => { if (visible) load(); }, [visible, load]);
  // Without the package, the intro says when Commander still keeps something on this PC.
  const loadFootprint = useCallback(async () => {
    try { setFootprint(await call<Footprint>("commander_footprint")); } catch { setFootprint(null); }
  }, []);
  useEffect(() => { if (visible && view && !view.installed) loadFootprint(); }, [visible, view, loadFootprint]);

  const lanWars = useMemo(() => (view?.wars ?? []).filter((w) => w.host === "lan"), [view]);
  const installed = !!view?.installed;
  const installedVersion = view?.installed?.version ?? null;

  // The Play choice can change the war being played: the frame hears of it through a fresh view.
  useEffect(() => { if (visible) load(); }, [choices?.playing]); // eslint-disable-line react-hooks/exhaustive-deps

  // A newer package on GitHub lights the package button. Once per run; a new install asks again.
  useEffect(() => {
    if (!visible || !installedVersion) return;
    packageChecked ??= call<string | null>("commander_package_check").catch(() => null);
    let live = true;
    packageChecked.then((v) => live && setNewer(v ?? null));
    return () => { live = false; };
  }, [visible, installedVersion]);

  // The first source: this PC when the package is there, else the first LAN war.
  useEffect(() => {
    if (!view || source) return;
    if (installed) setSource({ kind: "local" });
    else if (lanWars[0]) setSource({ kind: "lan", war: lanWars[0] });
  }, [view, source, installed, lanWars]);

  // The frame address: the server on this PC, started when needed, or the read-only screens of the LAN host.
  useEffect(() => {
    if (!source) { setFrameUrl(null); return; }
    if (source.kind === "lan") {
      setFrameUrl(`${source.war.base}/?war=${encodeURIComponent(source.war.id)}${source.war.key ? `&key=${encodeURIComponent(source.war.key)}` : ""}`);
      return;
    }
    if (!installed) { setFrameUrl(null); return; }
    let live = true;
    setStarting(true);
    setFailed(false);
    call<ServerInfo>("commander_server_start")
      .then((s) => { if (live) setFrameUrl(`http://127.0.0.1:${s.port}/?token=${s.token}`); })
      .catch((e) => { if (live) setFailed(true); notify("error", errorText(e)); })
      .finally(() => live && setStarting(false));
    // A source changed while the server started: this start no longer shows, and neither does its wait.
    return () => { live = false; setStarting(false); };
  }, [source, installed, retry]);

  const frameOrigin = frameUrl ? new URL(frameUrl).origin : null;
  const post = useCallback((msg: object) => {
    if (frame.current?.contentWindow && frameOrigin) frame.current.contentWindow.postMessage(msg, frameOrigin);
  }, [frameOrigin]);

  // A new frame says again which screen it shows.
  useEffect(() => { setPage(null); setTools(false); }, [frameUrl, frameKey]);

  // The Commander tab clicked while open: back to the wars on this PC, on the war list. A package that
  // reports the screen it shows goes there itself; an older one loads again.
  const lastHome = useRef(home);
  useEffect(() => {
    if (home === lastHome.current) return;
    lastHome.current = home;
    if (!installed) return;
    if (source?.kind !== "local") { setSource({ kind: "local" }); return; }
    if (page) { if (page !== "list") post({ type: "obsidian:home" }); }
    else setFrameKey((k) => k + 1);
  }, [home, installed, source, page, post]);

  const hello = useCallback(() => {
    const theme = document.documentElement.dataset.theme === "light" ? "light" : "dark";
    const css = getComputedStyle(document.documentElement);
    const num = (name: string) => Number(css.getPropertyValue(name)) || 1;
    post({ type: "obsidian:hello", theme, scale: num("--scale"), text: num("--text"), motion: document.documentElement.dataset.motion === "off" ? "off" : "on", active: visible, lang: document.documentElement.lang || "en", names: Object.fromEntries(view?.names ?? []), playing: view?.playing ?? null, game_running: running, bar_tools: true });
  }, [post, view, running, visible]);

  // Another tab open: the frame stops its polls and animations until the WARS tab shows again.
  useEffect(() => { post({ type: "obsidian:state", active: visible }); }, [visible, post]);

  // A theme, language, scale or text size switch while the frame is open reaches it as a new hello,
  // which every package version reads whole. Other style changes (the folder tint while dragging) don't.
  useEffect(() => {
    const root = document.documentElement;
    const key = () => [root.dataset.theme, root.dataset.motion, root.lang, root.style.getPropertyValue("--scale"), root.style.getPropertyValue("--text")].join("|");
    let last = key();
    const mo = new MutationObserver(() => {
      const k = key();
      if (k === last) return;
      last = k;
      hello();
    });
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "data-motion", "lang", "style"] });
    return () => mo.disconnect();
  }, [hello]);

  // The frame learns when the war being played or the game state changes.
  useEffect(() => { post({ type: "obsidian:state", playing: view?.playing ?? null, game_running: running }); }, [post, view?.playing, running]);

  const applied = (r: Done) => { setView(r.commander); setSnapshot(r.snapshot); reloadChoices(); };

  /** True once the war is the one the next launch plays. */
  const select = useCallback(async (pick: Pick, thenPlay: boolean): Promise<boolean> => {
    if (running) { notify("error", t("app.commander.gameRunning")); return false; }
    try {
      const r = await withTask(t("app.commander.selecting"), () => call<Done>("commander_select", { war: pick }), true);
      applied(r);
      if (thenPlay) onPlay();
      else notify("info", t("app.commander.selected", pick.name));
      return true;
    } catch (e) { notify("error", errorText(e)); return false; }
  }, [running, onPlay]);

  const official = useCallback(async () => {
    if (running) { notify("error", t("app.commander.gameRunning")); return; }
    try {
      applied(await withTask(t("app.commander.selecting"), () => call<Done>("commander_official"), true));
      notify("info", t("app.commander.officialSelected"));
    } catch (e) { notify("error", errorText(e)); }
  }, [running]);

  // The Enhanced War Client mod in the library (from GitHub when missing) and on in the active profile.
  const enhancedClient = useCallback(async () => {
    try {
      const r = await withTask(t("app.commander.clientInstalling"), () => call<{ switched: { installed: string | null; enabled: boolean }; snapshot: Snapshot }>("commander_enhanced_client"), true);
      setSnapshot(r.snapshot);
      if (r.switched.installed) notify("info", t("app.commander.clientInstalled", r.switched.installed));
      else if (r.switched.enabled) notify("info", t("app.commander.clientEnabled"));
    } catch (e) { notify("error", t("app.commander.clientFailed", errorText(e))); }
  }, []);

  // Messages from the frame, checked: the frame window, a known type, plain fields.
  useEffect(() => {
    const on = (e: MessageEvent) => {
      if (!frame.current || e.source !== frame.current.contentWindow || e.origin !== frameOrigin) return;
      const m = e.data as { type?: unknown; war?: unknown; name?: unknown; model?: unknown; page?: unknown; open?: unknown; tools?: unknown };
      if (!m || typeof m.type !== "string") return;
      if (m.type === "commander:ready") { setTools(m.tools === 1); hello(); return; }
      if (m.type === "commander:view") {
        if (m.tools === 1) setTools(true);
        if (m.page === "list" || m.page === "create" || m.page === "war") setPage(m.page);
        // A war made or changed in the frame shows in the Play choice.
        reloadChoices();
        return;
      }
      if (m.type === "commander:official") { official(); return; }
      // A war opened to LAN: a Linux firewall that shuts the ports gets the offer to open them.
      if (m.type === "commander:lan") { if (m.open === true && blocked) setAskFirewall(true); return; }
      // A new Enhanced war: the host gets the Enhanced War Client mod now, as players who join do on selecting.
      if (m.type === "commander:created") { if (knownModel(m.model) && source?.kind === "local") enhancedClient(); return; }
      if (m.type !== "commander:play" && m.type !== "commander:select") return;
      if (typeof m.war !== "string" || !/^[\w-]{1,32}$/.test(m.war)) return;
      const name = typeof m.name === "string" ? m.name.slice(0, 60) : m.war;
      // An Enhanced war plays through the Enhanced War Client mod, which the selection switches on.
      const model = knownModel(m.model);
      const pick: Pick | null = source?.kind === "lan"
        ? (source.war.id === m.war ? { id: m.war, name, host: "lan", base: source.war.base, computer: source.war.computer, model } : null)
        : { id: m.war, name, host: "local", model };
      if (pick) select(pick, m.type === "commander:play");
    };
    window.addEventListener("message", on);
    return () => window.removeEventListener("message", on);
  }, [frameOrigin, hello, official, select, source, enhancedClient, blocked]);


  const installed_ = (v: CommanderView) => {
    setView(v);
    setSource({ kind: "local" });
    packageChecked = null;
    setNewer(null);
    reloadChoices();
    notify("info", t("app.commander.installed", v.installed?.version ?? ""));
  };

  // The newest release from GitHub.
  const install = async () => {
    if (isLocked()) return;
    try {
      installed_(await withTask(t("app.commander.fetching"), () => call<CommanderView>("commander_fetch"), true));
    } catch (e) {
      const code = (e as { code?: string })?.code;
      notify("error", code === "NoRelease" || code === "NoUpdateAsset" ? t("app.commander.noRelease") : errorText(e));
    }
  };

  // A package ZIP from disk, such as a local build.
  const installFile = async () => {
    const path = await open({ filters: [{ name: t("app.commander.zipFilter"), extensions: ["zip"] }] });
    if (typeof path !== "string" || isLocked()) return;
    try {
      installed_(await withTask(t("app.commander.installing"), () => call<CommanderView>("commander_install", { path }), true));
    } catch (e) { notify("error", errorText(e)); }
  };

  // Import in the bar: Obsidian picks and reads the war file (a picker can't open inside the frame without
  // a click there), and the frame imports it as its own Import does.
  const importWar = async () => {
    const path = await open({ filters: [{ name: t("app.commander.importFilter"), extensions: ["json"] }] });
    if (typeof path !== "string") return;
    try {
      const text = await call<string>("commander_read_war_file", { path });
      post({ type: "obsidian:import", text });
    } catch (e) { notify("error", errorText(e)); }
  };

  const uninstall = async () => {
    setAsk(null);
    try {
      const v = await call<CommanderView>("commander_uninstall");
      setView(v);
      setSource(null);
      setFrameUrl(null);
      reloadChoices();
      notify("info", t("app.commander.uninstalled"));
    } catch (e) { notify("error", errorText(e)); }
  };

  // Everything Commander keeps on this PC goes; the dialog says what that is first.
  const wiped = (r: { commander: CommanderView; snapshot: Snapshot; report: WipeReport }) => {
    setAsk(null);
    setSource(null);
    setFrameUrl(null);
    setView(r.commander);
    setSnapshot(r.snapshot);
    setFootprint(null);
    loadFootprint();
    reloadChoices();
    notify("info", r.report.keptSaves.length ? t("app.commander.wipedKept", r.report.keptSaves.length) : t("app.commander.wiped"));
    const outcome = r.report.firewall.kind;
    if (outcome === "declined" || outcome === "failed") notify("error", t(fw?.linux ? "app.commander.firewallKeptLinux" : "app.commander.firewallKept"));
    void refreshFirewall();
  };

  const forget = async (war: WarRef) => {
    try {
      const v = await call<CommanderView>("commander_forget", { id: war.id });
      setView(v);
      reloadChoices();
      if (source?.kind === "lan" && source.war.id === war.id) setSource(null);
    } catch (e) { notify("error", errorText(e)); }
  };

  const openMenu = (e: { currentTarget: HTMLButtonElement }) => {
    if (menu) { setMenu(null); return; }
    const r = e.currentTarget.getBoundingClientRect();
    setMenu({ x: r.right - 240, y: r.bottom + 4, opener: e.currentTarget });
  };

  if (!view) return <div className="commander" />;

  const showTools = installed && tools && source?.kind === "local" && !!frameUrl;
  const dialogs = (
    <>
      {menu && (
        <ContextMenu x={Math.max(8, menu.x)} y={menu.y} opener={menu.opener} label={t("app.commander.package")} onClose={() => setMenu(null)} items={[
          ...(installed ? [
            { label: t("app.commander.packageVersion", view.installed?.version ?? ""), disabled: true },
            { label: newer ? t("app.commander.updateTo", newer) : t("app.commander.update"), icon: <UpdateIcon />, run: install, extra: newer ? <i className="cmd-pkg-dot" aria-hidden="true" /> : undefined },
          ] : []),
          { label: t("app.commander.installFile"), icon: <ImportIcon />, run: installFile },
          ...(blocked ? [{ label: t("app.commander.firewallAllow"), icon: <WallIcon />, run: () => setAskFirewall(true) }] : []),
          "sep",
          ...(installed ? [{ label: t("app.commander.uninstall"), icon: <TrashIcon />, run: () => setAsk("remove") }] : []),
          { label: t("app.commander.wipe"), icon: <TrashIcon />, danger: true, disabled: running, hint: running ? t("app.commander.gameRunning") : undefined, run: () => setAsk("wipe") },
        ]} />
      )}
      {ask === "remove" && (
        <Confirm title={t("app.commander.uninstall")} text={t("app.commander.uninstallText")} confirm={t("app.commander.uninstall")} onConfirm={uninstall} onCancel={() => setAsk(null)} />
      )}
      {askFirewall && fw?.backend && <FirewallDialog backend={fw.backend} onClose={() => setAskFirewall(false)} onDone={() => void refreshFirewall()} />}
      {ask === "wipe" && <WipeDialog linux={!!fw?.linux} running={running} onClose={() => setAsk(null)} onDone={wiped} />}
      {backups && <BackupsDialog canRestore={showTools} onClose={() => setOverlay(null)} onRestore={(text, name) => {
        setOverlay(null);
        post({ type: "obsidian:import", text });
        notify("info", t("app.commander.restored", name));
      }} />}
      {joining && <JoinDialog blocked={blocked} onAllow={() => setAskFirewall(true)} onClose={() => setJoining(false)} onJoin={(f) => {
        setJoining(false);
        const war: WarRef = { id: f.war, name: f.name, host: "lan", base: f.base, computer: f.computer, key: f.key };
        select({ id: f.war, name: f.name, host: "lan", base: f.base, computer: f.computer, model: knownModel(f.model), key: f.key, ownSaveOnly: !!f.ownSaveOnly, allowAchievements: !!f.allowAchievements }, false).then((ok) => { if (ok) { load(); setSource({ kind: "lan", war }); } });
      }} />}
    </>
  );

  if (!installed && lanWars.length === 0) {
    return (
      <div className="commander">
        <Intro onInstall={install} onInstallFile={installFile} onJoin={() => setJoining(true)} leftovers={hasData(footprint) ? footprint : null} onWipe={() => setAsk("wipe")} />
        {dialogs}
      </div>
    );
  }

  // The row of sources, LAN join, the war tools and the package sits at the top of the war list only. A
  // package that doesn't report the screen it shows keeps it always; without the package there is no war
  // list, so it stays too. Import and New War show for a package that said it takes them (`tools: 1`).
  const showBar = !installed || (source?.kind === "local" && (page === null || page === "list"));

  return (
    <div className="commander shell">
      {showBar && <div className="cmd-bar">
        <div className="cmd-sources" role="tablist">
          {installed && (
            <button role="tab" aria-selected={source?.kind === "local"} className={source?.kind === "local" ? "cmd-src cur" : "cmd-src"} onClick={() => setSource({ kind: "local" })}
              data-tip={t("app.commander.thisPcHint")}>
              <ThisPcIcon /><span>{t("app.commander.thisPc")}</span>
            </button>
          )}
          {lanWars.map((w) => {
            const s: Source = { kind: "lan", war: w };
            const cur = !!source && sameSource(source, s);
            return (
              <span key={w.id} className={cur ? "cmd-src lan cur" : "cmd-src lan"}>
                <button role="tab" aria-selected={cur} onClick={() => setSource(s)} data-tip={w.computer ? t("app.commander.hostedBy", w.computer) : undefined}>
                  <span>{w.name}</span>
                </button>
                <button className="cmd-forget" aria-label={t("app.commander.forget", w.name)} data-tip={t("app.commander.forget", w.name)} onClick={() => forget(w)}><CloseIcon /></button>
              </span>
            );
          })}
          <button className="btn cmd-join" onClick={() => setJoining(true)}>{t("app.commander.joinLan")}</button>
          {installed && <button className="btn cmd-tool" onClick={() => setOverlay({ kind: "backups" })} data-tip={t("app.commander.backupsHint")}><HistoryIcon /><span>{t("app.commander.backups")}</span></button>}
          {showTools && (
            <>
              <button className="btn cmd-tool" onClick={importWar} data-tip={t("app.commander.importWarHint")}><ImportIcon /><span>{t("app.commander.importWar")}</span></button>
              <button className="btn go cmd-tool" onClick={() => post({ type: "obsidian:create" })} data-tip={t("app.commander.newWarHint")}><PlusIcon /><span>{t("app.commander.newWar")}</span></button>
            </>
          )}
        </div>
        <div className="cmd-next">
          {!installed && <button className="btn" onClick={install}>{t("app.commander.install")}</button>}
          <button className={`btn icon cmd-pkg${menu ? " open" : ""}${newer ? " lit" : ""}`} aria-haspopup="menu" aria-expanded={!!menu}
            aria-label={newer ? `${t("app.commander.package")}: ${t("app.commander.updateFound", newer)}` : t("app.commander.package")}
            data-tip-title={menu || !newer ? undefined : t("app.commander.package")} data-tip={menu ? undefined : newer ? t("app.commander.updateFound", newer) : t("app.commander.package")} onClick={openMenu}>
            <PackageIcon />
            {newer && <i className="cmd-pkg-dot" aria-hidden="true" />}
          </button>
        </div>
      </div>}
      <div className="cmd-stage">
        {frameUrl ? (
          <iframe ref={frame} key={`${frameKey}:${frameUrl}`} className="cmd-frame" src={frameUrl} title={t("app.nav.commander")} sandbox="allow-scripts allow-same-origin allow-forms allow-downloads" />
        ) : (
          <div className="cmd-wait">
            {starting ? t("app.commander.starting") : failed && source?.kind === "local" ? (
              <>
                <span>{t("app.commander.serverFailed")}</span>
                <button className="btn" onClick={() => setRetry((n) => n + 1)}>{t("app.commander.retry")}</button>
              </>
            ) : t("app.commander.nothing")}
          </div>
        )}
      </div>
      {dialogs}
    </div>
  );
}

/** Remove All Commander Data: lists what Commander keeps here, with the war saves and the firewall
 *  rules as choices, since those are player progress and need Windows permission. */
function WipeDialog({ linux, running, onClose, onDone }: { linux: boolean; running: boolean; onClose: () => void; onDone: (r: { commander: CommanderView; snapshot: Snapshot; report: WipeReport }) => void }) {
  const [fp, setFp] = useState<Footprint | null>(null);
  const [saves, setSaves] = useState(true);
  const [firewall, setFirewall] = useState(true);
  const [busy, setBusy] = useState(false);
  // Once per opening: the count reads the firewall rules through netsh, which takes a moment.
  const close = useRef(onClose);
  close.current = onClose;
  useEffect(() => {
    call<Footprint>("commander_footprint").then(setFp).catch((e) => { notify("error", errorText(e)); close.current(); });
  }, []);
  const go = async () => {
    if (busy || running || !fp) return;
    setBusy(true);
    try {
      onDone(await withTask(t("app.commander.wiping"), () => call<{ commander: CommanderView; snapshot: Snapshot; report: WipeReport }>("commander_wipe", { saves: saves && !!fp?.saves.length, firewall: firewall && !!fp?.firewallRules }), true));
    } catch (e) {
      notify("error", errorText(e));
      setBusy(false);
    }
  };
  const mb = fp ? Math.max(0.1, fp.bytes / 1048576) : 0;
  const lines = fp ? [
    fp.package != null ? (fp.package ? t("app.commander.wipePackage", fp.package) : t("app.commander.wipePackageAny")) : null,
    fp.hosted ? t("app.commander.wipeHosted", fp.hosted) : null,
    fp.joined ? t("app.commander.wipeJoined", fp.joined) : null,
    t("app.commander.wipeFiles", mb.toFixed(1)),
  ].filter(Boolean) as string[] : [];
  return (
    <Confirm title={t("app.commander.wipe")} text={running ? t("app.commander.gameRunning") : t("app.commander.wipeText")} confirm={t("app.commander.wipeConfirm")} onConfirm={go} onCancel={onClose}>
      {!fp ? <p className="cmd-wipe-wait">{t("app.commander.wipeLooking")}</p> : (
        <div className="cmd-wipe">
          <ul>{lines.map((l) => <li key={l}>{l}</li>)}</ul>
          {fp.saves.length > 0 && (
            <button role="checkbox" aria-checked={saves} className="check-line" onClick={() => setSaves(!saves)} data-tip={fp.saves.map((s) => s.name).join("\n")}>
              <span className={saves ? "ck on" : "ck"} aria-hidden="true">{saves && <CheckIcon />}</span>
              {t("app.commander.wipeSaves", fp.saves.length)}
            </button>
          )}
          {fp.firewallRules > 0 && (
            <button role="checkbox" aria-checked={firewall} className="check-line" onClick={() => setFirewall(!firewall)} data-tip={t(linux ? "app.commander.wipeFirewallHintLinux" : "app.commander.wipeFirewallHint")}>
              <span className={firewall ? "ck on" : "ck"} aria-hidden="true">{firewall && <CheckIcon />}</span>
              {t("app.commander.wipeFirewall", fp.firewallRules)}
            </button>
          )}
        </div>
      )}
    </Confirm>
  );
}

function Intro({ onInstall, onInstallFile, onJoin, leftovers, onWipe }: { onInstall: () => void; onInstallFile: () => void; onJoin: () => void; leftovers: Footprint | null; onWipe: () => void }) {
  const left = leftovers ? [
    leftovers.hosted ? t("app.commander.wipeHosted", leftovers.hosted) : null,
    leftovers.joined ? t("app.commander.wipeJoined", leftovers.joined) : null,
    leftovers.saves.length ? t("app.commander.leftSaves", leftovers.saves.length) : null,
    leftovers.firewallRules ? t("app.commander.leftFirewall", leftovers.firewallRules) : null,
  ].filter(Boolean).join(", ") : "";
  return (
    <div className="cmd-intro">
      <div className="cmd-hero">
        <GalaxyArt />
        <div className="cmd-hero-text">
          <h1 className="cmd-title">OBSIDIAN COMMANDER</h1>
          <p className="cmd-lead">{t("app.commander.lead")}</p>
          <div className="cmd-actions">
            <button className="btn play" onClick={onInstall} data-tip={t("app.commander.installNote")}>{t("app.commander.install")}</button>
            <button className="btn" onClick={onJoin} data-tip={t("app.commander.joinHint")}>{t("app.commander.joinLan")}</button>
          </div>
          <p className="cmd-note"><button className="link" onClick={onInstallFile} data-tip={t("app.commander.installFileHint")}>{t("app.commander.installFile")}</button></p>
          {leftovers && (
            <p className="cmd-left">
              <span>{left ? t("app.commander.leftover", left) : t("app.commander.leftoverFiles")}</span>
              <button className="link" onClick={onWipe}>{t("app.commander.wipe")}</button>
            </p>
          )}
        </div>
      </div>
      <div className="cmd-cards">
        <div className="cmd-card"><h3>{t("app.commander.cardHost")}</h3><p>{t("app.commander.cardHostText")}</p></div>
        <div className="cmd-card"><h3>{t("app.commander.cardFriends")}</h3><p>{t("app.commander.cardFriendsText")}</p></div>
        <div className="cmd-card"><h3>{t("app.commander.cardSafe")}</h3><p>{t("app.commander.cardSafeText")}</p></div>
      </div>
    </div>
  );
}

/** The in-game war map in miniature: three fronts of ten rings around Super Earth. */
function GalaxyArt() {
  const fronts = [
    { from: -165, to: -60, color: "var(--cmd-cyborgs)" },
    { from: -45, to: 60, color: "var(--cmd-bugs)" },
    { from: 75, to: 180, color: "var(--cmd-illuminates)" },
  ];
  const arc = (r0: number, r1: number, a0: number, a1: number) => {
    const p = (r: number, a: number) => `${100 + r * Math.cos((a * Math.PI) / 180)} ${100 + r * Math.sin((a * Math.PI) / 180)}`;
    return `M${p(r0, a0)} A${r0} ${r0} 0 0 1 ${p(r0, a1)} L${p(r1, a1)} A${r1} ${r1} 0 0 0 ${p(r1, a0)}Z`;
  };
  return (
    <svg className="cmd-art" viewBox="0 0 200 200" aria-hidden="true">
      {fronts.map((f, i) => Array.from({ length: 10 }, (_, k) => {
        const r0 = 22 + k * 7.2, r1 = r0 + 6.4;
        const liberated = k < 3 + i;
        return <path key={`${i}-${k}`} d={arc(r0, r1, f.from, f.to)} className={liberated ? "cmd-art-lib" : ""} style={liberated ? undefined : { fill: f.color }} />;
      }))}
      <circle cx="100" cy="100" r="16" className="cmd-art-earth" />
    </svg>
  );
}

function JoinDialog({ blocked, onAllow, onClose, onJoin }: { blocked: boolean; onAllow: () => void; onClose: () => void; onJoin: (f: Found) => void }) {
  const [found, setFound] = useState<Found[] | null>(null);
  const [scanning, setScanning] = useState(false);
  const scan = useCallback(async () => {
    setScanning(true);
    try { setFound(await call<Found[]>("commander_scan", { ms: 3500 })); } catch (e) { notify("error", errorText(e)); setFound([]); }
    setScanning(false);
  }, []);
  useEffect(() => { scan(); }, [scan]);
  // A war over the internet: the announcements do not reach this PC, so the player types the address.
  const [address, setAddress] = useState("");
  const [invite, setInvite] = useState("");
  const [asking, setAsking] = useState(false);
  const ask = useCallback(async () => {
    if (!address.trim()) return;
    setAsking(true);
    try {
      const wars = await call<Found[]>("commander_ask", { address, key: invite });
      if (wars.length === 0) notify("error", t("app.commander.addressNone"));
      setFound((old) => [...wars, ...(old ?? []).filter((f) => !wars.some((w) => w.war === f.war && w.base === f.base))]);
    } catch (e) { notify("error", errorText(e)); }
    setAsking(false);
  }, [address, invite]);
  useLayer(onClose);
  return createPortal(
    <div className="modal-back" onPointerDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className="modal cmd-join-dialog" role="dialog" aria-modal="true" aria-label={t("app.commander.joinLan")}>
        <div className="head">
          <h2 className="cap">{t("app.commander.joinLan")}</h2>
          <button data-pad-back className="bare close" aria-label={t("app.close")} data-tip={t("app.close")} onClick={onClose}><CloseIcon /><PadGlyph role="east" /></button>
        </div>
        <p className="muted lead">{t("app.commander.joinLead")}</p>
        <div className="cmd-found" role="list" aria-label={t("app.commander.thisNetwork")} aria-busy={scanning}>
          <div className="cmd-found-head">
            <span>{t("app.commander.thisNetwork")}</span>
            <button className="btn small" disabled={scanning} onClick={scan}>{t("app.commander.scanAgain")}</button>
          </div>
          {scanning && <p className="cmd-found-empty"><span className="upd-spin" aria-hidden="true" />{t("app.commander.scanning")}</p>}
          {!scanning && found?.length === 0 && (
            <p className="cmd-found-empty">
              <span>
                {t("app.commander.noneFound")}
                {blocked && <> {t("app.commander.firewallJoinHint")} <button className="link" onClick={onAllow}>{t("app.commander.firewallAllow")}</button></>}
              </span>
            </p>
          )}
          {!scanning && found?.map((f) => (
            <div key={`${f.war}@${f.base}`} className="cmd-found-row" role="listitem">
              <div className="cmd-found-text">
                <b>{f.name}</b>
                <small>{tn("app.commander.foundLine", f.players, f.computer || f.base, f.season, f.players)}</small>
              </div>
              <button className="btn small play" onClick={() => onJoin(f)}>{t("app.commander.join")}</button>
            </div>
          ))}
        </div>
        <form className="cmd-join-address" onSubmit={(e) => { e.preventDefault(); ask(); }}>
          <h3>{t("app.commander.otherNetwork")}</h3>
          <div className="cmd-join-fields">
            <label className="cmd-join-field">
              <span>{t("app.commander.joinAddress")}</span>
              <input type="text" value={address} maxLength={120} spellCheck={false} autoComplete="off"
                placeholder={t("app.commander.addressHint")} onChange={(e) => setAddress(e.target.value)} />
            </label>
            <label className="cmd-join-field">
              <span>{t("app.commander.inviteCode")}</span>
              <input className="cmd-join-invite" type="text" value={invite} maxLength={32} spellCheck={false} autoComplete="off"
                data-tip={t("app.commander.inviteHint")} onChange={(e) => setInvite(e.target.value)} />
            </label>
          </div>
          <div className="modal-foot">
            <button type="button" className="btn" onClick={onClose}>{t("app.close")}</button>
            <button type="submit" className="btn play" disabled={asking || !address.trim()}>{asking && <span className="upd-spin" aria-hidden="true" />}{t("app.commander.addressFind")}</button>
          </div>
        </form>
      </div>
    </div>,
    document.body,
  );
}
