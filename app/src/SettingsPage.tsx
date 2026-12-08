// Settings (spec 4.4): System (game, other patches, the question before Play, language, updates, Obsidian Kit, data), Updates
// and Theme (colours, size, animations). One column of groups under headings, each with a "?" to the
// Wiki, as in Audiodiver. App settings save to app.json at once. The subtab scrolls; the header stays.
import { rangeAt } from "./range";
import { open } from "@tauri-apps/plugin-dialog";
import { useEffect, useState } from "react";
import { call, errorText, run, setSnapshot, taskText } from "./api";
import { BuildDialog } from "./BuildDialog";
import { Confirm } from "./Confirm";
import { withTask } from "./busy";
import { FolderIcon } from "./Icons";
import { LANGUAGES, language, t, tn } from "./i18n";
import { notify } from "./notices";
import { copyReport } from "./report";
import { Select } from "./Select";
import { Group, Row, Rows } from "./SettingRow";
import { updateSettings, useAppSettings } from "./settings";
import { motionOn, onHandheld, osReducesMotion, systemReducesMotion } from "./theme";
import type { AppSettings, Snapshot } from "./types";
import { UpdatesTab } from "./UpdatesTab";
import { installs } from "./updates";
import { usePad } from "./pad/pad";

type OtherPatch = { name: string; bundle: string; size: number; modified: number | null };
type SystemInfo = {
  dataDir: string; backups: { name: string; path: string }[]; chosenGameDir: string | null; logsDir: string | null;
  foreign: OtherPatch[]; removedPatches: string | null; patchCache: PatchCache | null;
};
/** The patches built beside the game, in bytes: in the game and named by the cache (no extra space), kept for later
 *  deploys, the limit, and what the last deploy put in the game (from the deploy record, so it stays after Clear). */
type PatchCache = { inGame: number; kept: number; keep: number; deployed: number };
/** The limits offered, as core/src/patch_cache.rs KEEP_CHOICES. */
const CACHE_KEEPS = [0, 1, 2, 5, 10].map((g) => g * 1024 ** 3);
type OtherPatchesRemoved = { snapshot: Snapshot; removed: number; keptIn: string | null };

export type SettingsTab = "system" | "updates" | "theme";
const TABS: SettingsTab[] = ["system", "updates", "theme"];

export function SettingsPage({ snap, tab, onTab }: { snap: Snapshot; tab: SettingsTab; onTab: (t: SettingsTab) => void }) {
  return (
    <div className="settings">
      <div className="head">
        <h1 className="cap">{t("app.nav.settings")}</h1>
        <div className="subtabs" role="tablist">
          {TABS.map((id) => (
            <button key={id} role="tab" aria-selected={tab === id} className={tab === id ? "cap cur" : "cap"} data-tip={t(`app.settings.${id}Tip`)} onClick={() => onTab(id)}>
              {t(`app.settings.${id}`)}
            </button>
          ))}
        </div>
      </div>
      <div className="view settings-body" key={tab}>
        {tab === "system" ? <SystemTab snap={snap} /> : tab === "updates" ? <UpdatesTab snap={snap} onSystem={() => onTab("system")} /> : <ThemeTab />}
      </div>
    </div>
  );
}

function Segmented<T extends string | number>({ value, options, onChange, label }: { value: T; options: [T, string][]; onChange: (v: T) => void; label: string }) {
  return (
    <div className="seg" role="radiogroup" aria-label={label}>
      {options.map(([v, text]) => (
        <button key={String(v)} role="radio" aria-checked={v === value} className={v === value ? "on" : undefined} onClick={() => v !== value && onChange(v)}>
          {text}
        </button>
      ))}
    </div>
  );
}

function stamp(name: string) {
  const m = /^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})/.exec(name);
  if (!m) return name;
  const d = new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]);
  return d.toLocaleString(language(), { dateStyle: "medium", timeStyle: "short" });
}

export function bytes(n: number) {
  const units = ["B", "KB", "MB", "GB"];
  let i = 0;
  while (n >= 1024 && i < units.length - 1) { n /= 1024; i++; }
  return `${n.toLocaleString(language(), { maximumFractionDigits: i ? 1 : 0 })} ${units[i]}`;
}

const GAME_TONE: Record<Snapshot["game"], string> = { supported: "ok", running: "busy", unknown: "bad", notFound: "bad" };

function SystemTab({ snap }: { snap: Snapshot }) {
  const settings = useAppSettings()!;
  const [info, setInfo] = useState<SystemInfo | null>(null);
  const [checking, setChecking] = useState(false);
  const [removing, setRemoving] = useState(false);
  useEffect(() => {
    let live = true;
    call<SystemInfo>("system_info").then((i) => live && setInfo(i)).catch((e) => notify("error", errorText(e)));
    return () => { live = false; };
  }, [snap]);
  const openFolder = (path: string) => call("open_folder", { path }).catch((e) => notify("error", errorText(e)));
  const change = async () => {
    const picked = await open({ directory: true, defaultPath: snap.gameDir ?? undefined, title: t("app.settings.pickGame") });
    if (typeof picked === "string") run("set_game_dir", { path: picked });
  };
  const [buildOpen, setBuildOpen] = useState(false);
  const check = async () => {
    setChecking(true);
    await run("check_game");
    setChecking(false);
  };
  const removeOthers = async () => {
    setRemoving(false);
    try {
      const r = await withTask(taskText("remove_other_patches"), () => call<OtherPatchesRemoved>("remove_other_patches"));
      setSnapshot(r.snapshot);
      notify("info", tn("app.settings.otherRemoved", r.removed));
    } catch (e) {
      notify("error", errorText(e));
    }
  };
  const clearCache = async () => {
    try {
      await call("clear_patch_cache");
      setInfo(await call<SystemInfo>("system_info"));
    } catch (e) {
      notify("error", errorText(e));
    }
  };
  const setCacheKeep = async (keep: number) => {
    try {
      await call("set_patch_cache_keep", { bytes: keep });
      setInfo(await call<SystemInfo>("system_info"));
    } catch (e) {
      notify("error", errorText(e));
    }
  };
  const running = snap.game === "running";
  const others = info?.foreign ?? [];

  return (
    <div className="set-page">
      <Group title={t("app.settings.game")} help="deploy-and-purge#the-build-check" tip={t("app.settings.gameTip")}>
        <div className={`game-card ${GAME_TONE[snap.game]}`}>
          <span className="game-dot" aria-hidden="true" />
          <div className="game-text">
            <b>{t(`app.settings.state.${snap.game}`)}</b>
            <span className="mono">{snap.gameDir ?? t("app.game.notFound")}</span>
            <small>{t(`app.settings.build.${snap.game}`)}{snap.gameDir ? ` ${info?.chosenGameDir ? t("app.settings.chosenByYou") : t("app.settings.foundSteam")}` : ""}</small>
          </div>
        </div>
        <div className="set-btns">
          {snap.gameDir && <button className="btn small" onClick={() => openFolder(snap.gameDir!)}><FolderIcon />{t("app.settings.openFolder")}</button>}
          <button className="btn small" onClick={change}>{t("app.settings.changeFolder")}</button>
          {info?.chosenGameDir && <button className="btn small" onClick={() => run("set_game_dir", { path: null })} data-tip={t("app.settings.useSteamHint")}>{t("app.settings.useSteam")}</button>}
          <button className="btn small" onClick={check} disabled={checking || !snap.gameDir}>{t("app.settings.checkAgain")}</button>
          {snap.game === "unknown" && <button className="btn small" onClick={() => setBuildOpen(true)} aria-haspopup="dialog">{t("app.settings.buildDetails")}</button>}
        </div>
        {buildOpen && snap.game === "unknown" && <BuildDialog snap={snap} onClose={() => setBuildOpen(false)} />}
      </Group>

      {snap.gameDir && (
        <Group title={t("app.settings.otherPatches")} count={others.length}>
          {info && others.length === 0 && <p className="set-note">{t("app.settings.otherNone")}</p>}
          {others.length > 0 && (
            <>
              <p className="set-note">{t("app.settings.otherHint")}</p>
              <div className="patch-table" role="table" aria-label={t("app.settings.otherPatches")}>
                <div className="pt-row pt-head" role="row">
                  <span role="columnheader">{t("app.settings.otherFile")}</span>
                  <span role="columnheader">{t("app.settings.otherSize")}</span>
                  <span role="columnheader">{t("app.settings.otherDate")}</span>
                </div>
                {others.map((p) => (
                  <div key={p.name} className="pt-row" role="row">
                    <span className="mono" role="cell">{p.name}</span>
                    <span role="cell">{bytes(p.size)}</span>
                    <span role="cell">{p.modified ? new Date(p.modified * 1000).toLocaleDateString(language(), { dateStyle: "medium" }) : ""}</span>
                  </div>
                ))}
              </div>
            </>
          )}
          {(others.length > 0 || info?.removedPatches) && (
            <div className="set-btns">
              {others.length > 0 && (
                <button className="btn small danger" onClick={() => setRemoving(true)} disabled={running} data-tip={running ? t("app.action.closeGameFirst") : t("app.settings.otherRemoveHint")}>
                  {t("app.settings.otherRemove")}
                </button>
              )}
              {info?.removedPatches && <button className="btn small" onClick={() => openFolder(info.removedPatches!)}><FolderIcon />{t("app.settings.otherKept")}</button>}
            </div>
          )}
        </Group>
      )}

      <Group title={t("app.settings.general")}>
        <Rows label={t("app.settings.general")}>
          <Row title={t("app.settings.askVanilla")} note={t("app.settings.askVanillaHint")} help="deploy-and-purge#deploy">
            <button role="switch" aria-checked={settings.askVanillaPlay} aria-label={t("app.settings.askVanilla")} className={settings.askVanillaPlay ? "sw on" : "sw"}
              onClick={() => updateSettings({ askVanillaPlay: !settings.askVanillaPlay })} />
          </Row>
          <Row title={t("app.settings.languageLabel")}>
            <Select value={settings.language ?? ""} label={t("app.settings.language")}
              options={[{ value: "", label: t("app.settings.systemLanguage") }, ...LANGUAGES.map(([value, label]) => ({ value, label }))]}
              onChange={(v) => updateSettings({ language: v || null })} />
          </Row>
          {installs(snap) && (
            <Row title={t("app.settings.updateMode")} note={t(`app.settings.updates.${settings.updates}Hint`)} help="how-obsidian-works#updating-obsidian">
              <Segmented<AppSettings["updates"]> value={settings.updates} label={t("app.settings.updateMode")}
                options={(["manual", "prompt", "auto"] as const).map((v) => [v, t(`app.settings.updates.${v}`)])}
                onChange={(v) => updateSettings({ updates: v })} />
            </Row>
          )}
        </Rows>
      </Group>

      <SteamGroup />

      <ControllerGroup settings={settings} />

      <Group title={t("app.settings.data")} help="how-obsidian-works#where-your-files-are">
        <div className="game-card set-data">
          <FolderIcon />
          <div className="game-text">
            <b>{t("app.settings.dataFolder")}</b>
            <span className="mono">{info?.dataDir ?? ""}</span>
            <small>{snap.portable ? t("app.settings.portable") : t("app.settings.dataHint")}</small>
          </div>
        </div>
        <div className="set-btns">
          {info && <button className="btn small" onClick={() => openFolder(info.dataDir)}><FolderIcon />{t("app.settings.openFolder")}</button>}
        </div>
      </Group>

      {info?.patchCache != null && (
        <Group title={t("app.settings.patchCacheTitle")} help="deploy-and-purge#purge">
          <p className="set-note set-cache-use">{t("app.settings.patchCacheUse", bytes(info.patchCache.kept), bytes(info.patchCache.deployed))}</p>
          <Rows label={t("app.settings.patchCacheTitle")}>
            <Row title={t("app.settings.patchCacheKeep")} note={t("app.settings.patchCacheKeepHint")}>
              <Segmented<number> value={info.patchCache.keep} label={t("app.settings.patchCacheKeep")}
                options={CACHE_KEEPS.map((b) => [b, b === 0 ? t("app.settings.patchCacheOff") : bytes(b)])}
                onChange={setCacheKeep} />
            </Row>
          </Rows>
          <div className="set-btns">
            <button className="btn small" onClick={clearCache} disabled={info.patchCache.kept + info.patchCache.inGame === 0} data-tip={t("app.settings.patchCacheHint")}>{t("app.settings.patchCacheClear")}</button>
          </div>
        </Group>
      )}

      <Group title={t("app.settings.backups")}>
        <p className="set-note">{info && info.backups.length === 0 ? t("app.settings.noBackups") : t("app.settings.backupsHint")}</p>
        {info && info.backups.length > 0 && (
          <div className="patch-table set-backups" role="list" aria-label={t("app.settings.backups")}>
            {info.backups.map((b) => (
              <div key={b.name} className="pt-row" role="listitem">
                <span>{stamp(b.name)}</span>
                <button className="btn small" onClick={() => openFolder(b.path)}><FolderIcon />{t("app.settings.open")}</button>
              </div>
            ))}
          </div>
        )}
      </Group>

      <Group title={t("app.settings.report")} help="troubleshooting#asking-for-help">
        <p className="set-note">{t("app.settings.reportHint")}</p>
        <div className="set-btns">
          <button className="btn small" onClick={copyReport}>{t("app.crash.copyReport")}</button>
          {info?.logsDir && <button className="btn small" onClick={() => openFolder(info.logsDir!)}><FolderIcon />{t("app.settings.logs")}</button>}
        </div>
      </Group>

      {removing && (
        <Confirm title={t("app.settings.otherRemove")} text={tn("app.settings.otherRemoveText", others.length)} confirm={t("app.settings.otherRemove")}
          onCancel={() => setRemoving(false)} onConfirm={removeOthers} />
      )}
    </div>
  );
}

type SteamShortcut = { available: boolean; added: boolean; steamRunning: boolean; canRestart: boolean };

/** Obsidian in the Steam library, as a non-Steam game. Steam rewrites the shortcut file when it closes,
 *  so an open Steam is closed and started again, after a confirmation. */
function SteamGroup() {
  const [state, setState] = useState<SteamShortcut | null>(null);
  const [asking, setAsking] = useState<boolean | null>(null);
  useEffect(() => { call<SteamShortcut>("steam_shortcut").then(setState).catch(() => setState(null)); }, []);
  if (!state?.available) return null;
  const apply = async (add: boolean) => {
    setAsking(null);
    try {
      setState(await withTask(t("app.task.steamShortcut"), () => call<SteamShortcut>("set_steam_shortcut", { add })));
      notify("info", t(add ? "app.settings.steamAdded" : "app.settings.steamRemoved"));
    } catch (e) {
      notify("error", errorText(e));
    }
  };
  const ask = async (add: boolean) => {
    const now = await call<SteamShortcut>("steam_shortcut").catch(() => state);
    setState(now);
    if (now.steamRunning && !now.canRestart) notify("error", t("app.error.SteamOpen"));
    else if (now.steamRunning) setAsking(add);
    else void apply(add);
  };
  return (
    <Group title={t("app.settings.steam")}>
      <Rows label={t("app.settings.steam")}>
        <Row title={t("app.settings.steamShortcut")} note={state.steamRunning && !state.canRestart ? t("app.settings.steamCloseFirst") : t(state.added ? "app.settings.steamShortcutOn" : "app.settings.steamShortcutHint")}>
          <button className="btn small" onClick={() => ask(!state.added)}>
            {t(state.added ? "app.settings.steamRemove" : "app.settings.steamAdd")}
          </button>
        </Row>
      </Rows>
      {asking !== null && (
        <Confirm title={t(asking ? "app.settings.steamAdd" : "app.settings.steamRemove")} text={t("app.settings.steamRestart")}
          confirm={t("app.settings.steamRestartConfirm")} onCancel={() => setAsking(null)} onConfirm={() => apply(asking)} />
      )}
    </Group>
  );
}

/** The controller: which button pictures show, and how fast the left stick moves the cursor. */
function ControllerGroup({ settings }: { settings: AppSettings }) {
  const pad = usePad();
  return (
    <Group title={t("app.settings.controller")} help="tab-settings#controller">
      <Rows label={t("app.settings.controller")}>
        <Row title={t("app.settings.padGlyphs")} note={pad.name ? t("app.settings.padFound", pad.name) : t("app.settings.padNone")}>
          <Segmented<AppSettings["padGlyphs"]> value={settings.padGlyphs} label={t("app.settings.padGlyphs")}
            options={(["auto", "xbox", "playstation", "nintendo"] as const).map((v) => [v, t(`app.settings.padGlyphs.${v}`)])}
            onChange={(padGlyphs) => updateSettings({ padGlyphs })} />
        </Row>
        <Row title={t("app.settings.padSpeed")} note={t("app.settings.padSpeedHint")}>
          <Segmented label={t("app.settings.padSpeed")} value={settings.padSpeed} onChange={(padSpeed) => updateSettings({ padSpeed })}
            options={([50, 75, 100, 150, 200] as const).map((v) => [v, `${v} %`])} />
        </Row>
      </Rows>
    </Group>
  );
}

/** Mod Folder Tint: the rows follow the handle while it moves, and the setting saves when it is let go. */
function TintSlider({ value }: { value: number }) {
  const [v, setV] = useState(value);
  useEffect(() => setV(value), [value]);
  const show = (n: number) => {
    setV(n);
    document.documentElement.style.setProperty("--ft", String(n / 100));
  };
  const commit = () => v !== value && updateSettings({ folderTint: v });
  return (
    <div className="num-ctl">
      <input type="range" min={5} max={100} step={5} value={v} aria-label={t("app.settings.folderTint")}
        style={{ "--pct": `${(((v - 5) / 95) * 100).toFixed(2)}%` } as React.CSSProperties}
        onChange={(e) => show(Number(e.target.value))} onPointerDown={(e) => { const n = rangeAt(e); if (n !== null) show(n); }} onPointerUp={commit} onKeyUp={commit} onBlur={commit} />
      <span className="num-val">{v} %</span>
    </div>
  );
}

function ThemeTab() {
  const s = useAppSettings()!;
  const motion = motionOn(s.motion, systemReducesMotion());
  return (
    <div className="set-page">
      <Group title={t("app.settings.appearance")}>
        <Rows label={t("app.settings.appearance")}>
          <Row title={t("app.settings.colours")}>
            <Segmented label={t("app.settings.colours")} value={s.theme} onChange={(theme) => updateSettings({ theme })}
              options={[["default", t("app.settings.theme.default")], ["light", t("app.settings.theme.light")]]} />
          </Row>
          <Row title={t("app.settings.scale")} note={t("app.settings.scaleHint")}>
            <Segmented label={t("app.settings.scale")} value={s.scale} onChange={(scale) => updateSettings({ scale })}
              options={([90, 100, 110, 125, 150, 175, 200] as const).map((v) => [v, `${v} %`])} />
          </Row>
          <Row title={t("app.settings.textSize")} note={t("app.settings.textSizeHint")}>
            <Segmented label={t("app.settings.textSize")} value={s.text} onChange={(text) => updateSettings({ text })}
              options={[["small", t("app.settings.text.small")], ["normal", t("app.settings.text.normal")], ["large", t("app.settings.text.large")], ["larger", t("app.settings.text.larger")]]} />
          </Row>
          <Row title={t("app.settings.folderTint")}>
            <TintSlider value={s.folderTint} />
          </Row>
        </Rows>
      </Group>
      <Group title={t("app.settings.motion")}>
        <Rows label={t("app.settings.motion")}>
          <Row title={t("app.settings.animations")} note={s.motion === null && onHandheld() ? t("app.settings.animationsHandheld") : s.motion === null && osReducesMotion() ? t("app.settings.animationsSystem") : t("app.settings.animationsHint")}>
            <button role="switch" aria-checked={motion} aria-label={t("app.settings.animations")} className={motion ? "sw on" : "sw"}
              onClick={() => updateSettings({ motion: !motion })} />
          </Row>
        </Rows>
      </Group>
    </div>
  );
}
