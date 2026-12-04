// The Mods page: header, crash banner, the table and the drawer (spec 4.1 and 4.2). Checked mods
// get a bar of batch actions over the foot of the list, so the rows stay where they are; a right
// click opens the same actions for one mod or folder. The line between the table and the drawer
// drags to resize them.
import { useEffect, useMemo, useRef, useState, type PointerEvent } from "react";
import { openUrl } from "../opener";
import { call, errorText, run } from "../api";
import { notify } from "../notices";
import { SortDialog, SortIcon, type SortPlan } from "./SortDialog";
import { Confirm } from "../Confirm";
import { ContextMenu, type MenuItem } from "../ContextMenu";
import { ChevronIcon, CloseIcon, DeployIcon, ExternalIcon, FolderAddIcon, FolderIcon, ImportIcon, DropIcon, LockIcon, PlusIcon, ProfilesIcon, PurgeIcon, SearchIcon, SlidersIcon, StoreIcon, SwitchOffIcon, SwitchOnIcon, TrashIcon, UnlockIcon, UpArrowIcon, UpdateIcon } from "../Icons";
import { dragResize, keepWidth } from "../dragResize";
import { language, pick, t, tn } from "../i18n";
import { go, useNav } from "../nav";
import { ProfileGuards, ProfilesDialog } from "../ProfilesDialog";
import { Thumb } from "../Thumb";
import type { ModRow, Snapshot } from "../types";
import { winners } from "./conflicts";
import { CrashBanner } from "./CrashBanner";
import { Problems } from "./Problems";
import { Drawer } from "./Drawer";
import { copyText, pastedMods, pastedPaths } from "./clipboard";
import { importPaths, pickAndImport } from "./dropImport";
import { useListKeys } from "../shortcuts";
import { DeleteFolder, FOLDER_COLORS, FolderDialog } from "./FolderDialog";
import { changes, flatten, lines, moveMods, nudge, pinned, toEnd, toTree, type Node } from "./layout";
import { ModTable, type MenuTarget } from "./ModTable";
import { changelogUrl, checkModUpdates, offered, updateMod, updateMods, useModUpdates } from "./modUpdates";
import { filterMods } from "./rows";

/** A mod, or the conflicts with those of one mod first. */
export type DrawerView = { kind: "mod"; id: string; tab?: "deps" } | { kind: "conflicts"; focus?: string } | null;

type Ask =
  | { kind: "newFolder"; ids: string[] }
  | { kind: "editFolder"; id: string }
  | { kind: "deleteFolder"; id: string }
  | { kind: "remove"; ids: string[] }
  | { kind: "update"; id: string }
  | null;

const DRAWER_KEY = "obsidian.drawerWidth";
const DRAWER_MIN_PX = 300;
const LIST_MIN_PX = 420;

function savedWidth(): number {
  try {
    return Number(localStorage.getItem(DRAWER_KEY)) || 0;
  } catch {
    return 0;
  }
}

export function ModsPage({ snap, busy, onPurge, onDeploy }: { snap: Snapshot; busy: boolean; onPurge: () => void; onDeploy: () => void }) {
  const gameRunning = snap.game === "running";
  const gameMissing = snap.game === "notFound";
  const locked = busy || gameRunning || gameMissing;
  const lockedWhy = gameRunning ? t("app.action.closeGameFirst") : gameMissing ? t("app.error.GameNotFound") : undefined;
  const changesWaiting = snap.changes === "Waiting";
  const [query, setQuery] = useState("");
  const [pending, setPending] = useState<Node[] | null>(null);
  const [view, setView] = useState<DrawerView>(null);
  const [profiles, setProfiles] = useState(false);
  const [checked, setChecked] = useState<Set<string>>(new Set());
  // One menu open at most: the row menu, the Add menu, the profile menu or the tools menu. Opening one closes another,
  // and each closes only itself.
  type RowMenu = { x: number; y: number; up?: boolean; target: MenuTarget };
  type AddMenu = { x: number; y: number };
  type ProfileMenu = { x: number; y: number; opener: HTMLElement };
  const [shownMenu, setShownMenu] = useState<({ kind: "row" } & RowMenu) | ({ kind: "add" } & AddMenu) | ({ kind: "tools" } & AddMenu) | ({ kind: "profile" } & ProfileMenu) | null>(null);
  const menu = shownMenu?.kind === "row" ? shownMenu : null;
  const addMenu = shownMenu?.kind === "add" ? shownMenu : null;
  const toolsMenu = shownMenu?.kind === "tools" ? shownMenu : null;
  const profileMenu = shownMenu?.kind === "profile" ? shownMenu : null;
  const setMenu = (v: RowMenu | null) => setShownMenu((o) => (v ? { kind: "row", ...v } : o?.kind === "row" ? null : o));
  const setAddMenu = (v: AddMenu | null) => setShownMenu((o) => (v ? { kind: "add", ...v } : o?.kind === "add" ? null : o));
  const setToolsMenu = (v: AddMenu | null) => setShownMenu((o) => (v ? { kind: "tools", ...v } : o?.kind === "tools" ? null : o));
  const setProfileMenu = (v: ProfileMenu | null) => setShownMenu((o) => (v ? { kind: "profile", ...v } : o?.kind === "profile" ? null : o));
  const [ask, setAsk] = useState<Ask>(null);
  const [width, setWidth] = useState(savedWidth);
  const [sortPlan, setSortPlan] = useState<SortPlan | null>(null);
  /** The last sort, for Undo: the tree before it and the order it left. */
  const [sorted, setSorted] = useState<{ before: Node[]; after: string; count: number } | null>(null);
  const modUpdates = useModUpdates();
  const body = useRef<HTMLDivElement>(null);
  const search = useRef<HTMLInputElement>(null);
  const { tab } = useNav();
  const profileImage = snap.profileRows.find((p) => p.name === snap.profile)?.image ?? null;
  /** Other profiles to switch to: the profile button opens a menu of them. */
  const choose = snap.profileRows.length > 1;
  const openProfileMenu = (el: HTMLElement) => {
    const r = el.getBoundingClientRect();
    setProfileMenu({ x: r.left, y: r.bottom + 4, opener: el });
  };
  /** Manage opens the profiles dialog; below it every profile, with its color and guardrails, switches on a click. */
  const profileItems = (): MenuItem[] => [
    { label: t("app.profiles.manage"), icon: <SlidersIcon />, run: () => setProfiles(true) },
    "sep",
    ...snap.profileRows.map((p): MenuItem => ({
      label: p.name, swatch: p.color ?? "var(--gold)", checked: p.name === snap.profile, extra: <span className="ctx-guards"><ProfileGuards p={p} /></span>,
      run: () => { if (p.name !== snap.profile) run("use_profile", { name: p.name }); },
    })),
  ];

  const byId = useMemo(() => new Map(snap.mods.map((m) => [m.id, m])), [snap.mods]);
  const lang = language();
  const names = useMemo(() => new Map(snap.mods.map((m) => [m.id, pick(m.name, m.id)])), [snap.mods, lang]); // eslint-disable-line react-hooks/exhaustive-deps
  const saved = useMemo(() => toTree(snap.mods, snap.folders), [snap.mods, snap.folders]);
  const tree = pending ?? saved;
  const order = useMemo(() => flatten(tree), [tree]);
  const searching = query.trim() !== "";
  const rows = filterMods(order.flatMap((id) => byId.get(id) ?? []), query);
  const shownConflicts = useMemo(() => (pending ? winners(snap.conflicts, order) : snap.conflicts), [snap.conflicts, pending, order]);

  // Checks go with mods that leave the library.
  useEffect(() => {
    setChecked((c) => (([...c].every((id) => byId.has(id))) ? c : new Set([...c].filter((id) => byId.has(id)))));
  }, [byId]);

  // This page stays mounted behind the other tabs, so Ctrl+F only belongs to it while it shows.
  useEffect(() => {
    if (tab !== "mods") return;
    const key = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "f") {
        e.preventDefault();
        search.current?.focus();
        search.current?.select();
      }
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [tab]);

  // Each change of order is numbered: the end of one that a newer one followed leaves the newer
  // order on screen, instead of the saved order of the older one until the newer lands.
  const arranging = useRef(0);
  const arrange = async (next: Node[]) => {
    const { ids, moves } = changes(saved, next);
    const n = ++arranging.current;
    setPending(next);
    await run("set_order", { ids, moves });
    if (n === arranging.current) setPending(null);
  };

  // Sort Mods: the preview first, then the order it showed; Undo puts the tree from before back.
  const openSort = () => call<SortPlan>("sort_preview").then(setSortPlan, (e) => notify("error", errorText(e)));
  const applySort = async (plan: SortPlan) => {
    const before = saved;
    setSortPlan(null);
    if (await run("apply_sort", { ids: plan.order, moved: plan.moves.map((m) => m.id) })) {
      setSorted({ before, after: plan.order.join("\n"), count: plan.moves.length });
    }
  };
  const undoSort = (s: { before: Node[] }) => {
    setSorted(null);
    arrange(s.before);
  };
  // The Undo bar goes with the next change to the order, and after a while.
  useEffect(() => {
    if (sorted && order.join("\n") !== sorted.after) setSorted(null);
  }, [order, sorted]);
  useEffect(() => {
    if (!sorted) return;
    const timer = setTimeout(() => setSorted(null), 15000);
    return () => clearTimeout(timer);
  }, [sorted]);
  const check = (ids: string[], on: boolean) =>
    setChecked((c) => {
      const n = new Set(c);
      for (const id of ids) if (on) n.add(id); else n.delete(id);
      return n;
    });
  const inOrder = (ids: string[]) => order.filter((id) => ids.includes(id));
  const folderOf = (id: string) => snap.folders.find((f) => f.id === id);
  const membersOf = (id: string) => snap.mods.filter((m) => m.folder === id).map((m) => m.id);

  // Ctrl+A checks the mods the list shows (the search applies, closed folders keep theirs), or unchecks
  // them when all are checked, as the box in the header does. Ctrl+C copies the checked mods (or the
  // open one) as names and versions; Ctrl+V checks the mods a pasted list names, or imports pasted paths.
  const clipMod = (id: string) => ({ id, name: names.get(id) ?? id, version: byId.get(id)?.version ?? null });
  useListKeys(tab === "mods", {
    selectAll: () => {
      const shown = searching ? rows.map((r) => r.id) : lines(tree).flatMap((l) => (l.kind === "mod" ? [l.id] : []));
      if (shown.length) check(shown, !shown.every((id) => checked.has(id)));
    },
    copy: () => {
      const ids = checked.size ? inOrder([...checked]) : view?.kind === "mod" && byId.has(view.id) ? [view.id] : [];
      if (!ids.length) return null;
      notify("info", tn("app.mods.copied", ids.length));
      return copyText(ids.map(clipMod));
    },
    paste: (text) => {
      const paths = pastedPaths(text);
      if (paths) return void importPaths(paths);
      const ids = pastedMods(text, order.map(clipMod));
      if (!ids.length) return notify("info", t("app.mods.pasteNone"));
      check(ids, true);
      notify("info", tn("app.mods.pasteChecked", ids.length));
    },
  });

  /** The actions for some mods: the menu of a row, or of every checked mod on a right click (or the Menu key) on one of them. */
  const modItems = (ids: string[]): MenuItem[] => {
    const one = ids.length === 1 ? byId.get(ids[0]) : undefined;
    const allOn = ids.every((id) => byId.get(id)?.on);
    const allOff = ids.every((id) => !byId.get(id)?.on);
    const inFolder = ids.some((id) => byId.get(id)?.folder && !pinned(tree, id));
    const fixed = searching || ids.every((id) => pinned(tree, id));
    const update = one ? offered(modUpdates.found, one) : null;
    return [
      ...(one ? [{ label: t("app.menu.details"), run: () => setView({ kind: "mod", id: one.id }) } as MenuItem] : []),
      ...(one && update ? [{ label: t("app.mods.updateTo", update), run: () => setAsk({ kind: "update", id: one.id }) } as MenuItem] : []),
      ...(one ? ["sep" as const] : []),
      { label: t("app.menu.enable"), disabled: allOn, run: () => run("set_enabled", { ids, on: true }) },
      { label: t("app.menu.disable"), disabled: allOff, run: () => run("set_enabled", { ids, on: false }) },
      "sep",
      { label: t("app.menu.moveTop"), disabled: fixed, run: () => arrange(toEnd(tree, ids, "top")) },
      ...(one ? [
        { label: t("app.menu.moveUp"), hint: "Alt+↑", disabled: fixed, run: () => arrange(nudge(tree, one.id, -1)) } as MenuItem,
        { label: t("app.menu.moveDown"), hint: "Alt+↓", disabled: fixed, run: () => arrange(nudge(tree, one.id, 1)) } as MenuItem,
      ] : []),
      { label: t("app.menu.moveBottom"), disabled: fixed, run: () => arrange(toEnd(tree, ids, "bottom")) },
      {
        label: t("app.menu.moveToFolder"), icon: <FolderIcon />, disabled: fixed,
        sub: [
          ...snap.folders.filter((f) => !f.locked).map((f): MenuItem => ({ label: f.name, swatch: f.color, run: () => arrange(moveMods(tree, inOrder(ids), { folder: f.id, index: Infinity })) })),
          ...(snap.folders.some((f) => !f.locked) ? ["sep" as const] : []),
          { label: t("app.menu.newFolder"), run: () => setAsk({ kind: "newFolder", ids: inOrder(ids) }) },
          ...(inFolder ? [{ label: t("app.menu.outOfFolder"), run: () => arrange(moveFolderless(ids)) } as MenuItem] : []),
        ],
      },
      "sep",
      { label: ids.length > 1 ? tn("app.menu.removeN", ids.length) : t("app.menu.remove"), icon: <TrashIcon />, danger: true, run: () => setAsk({ kind: "remove", ids }) },
    ];
  };
  /** Takes mods out of their folders, right after the folder they were in. */
  const moveFolderless = (ids: string[]) => {
    let next = tree;
    for (const id of inOrder(ids).reverse()) {
      const f = byId.get(id)?.folder;
      if (!f) continue;
      const at = next.findIndex((n) => n.kind === "folder" && n.folder.id === f);
      next = moveMods(next, [id], { folder: null, index: at + 1 });
    }
    return next;
  };
  const folderItems = (id: string): MenuItem[] => {
    const f = folderOf(id)!;
    const ids = membersOf(id);
    return [
      { label: f.collapsed ? t("app.menu.expand") : t("app.menu.collapse"), run: () => run("edit_folder", { id, collapsed: !f.collapsed }) },
      { label: f.locked ? t("app.menu.unlock") : t("app.menu.lock"), icon: f.locked ? <UnlockIcon /> : <LockIcon />, run: () => run("edit_folder", { id, locked: !f.locked }) },
      { label: t("app.menu.editFolder"), disabled: f.locked, run: () => setAsk({ kind: "editFolder", id }) },
      { label: t("app.folder.color"), disabled: f.locked, sub: [{ colors: FOLDER_COLORS, current: f.color, pick: (color) => run("edit_folder", { id, color }) }] },
      "sep",
      { label: t("app.menu.enableAll"), disabled: !ids.length || ids.every((m) => byId.get(m)?.on), run: () => run("set_enabled", { ids, on: true }) },
      { label: t("app.menu.disableAll"), disabled: !ids.length || ids.every((m) => !byId.get(m)?.on), run: () => run("set_enabled", { ids, on: false }) },
      { label: t("app.menu.checkAll"), disabled: !ids.length, run: () => check(ids, true) },
      "sep",
      { label: t("app.menu.deleteFolder"), icon: <TrashIcon />, danger: true, disabled: f.locked, run: () => (ids.length ? setAsk({ kind: "deleteFolder", id }) : run("delete_folder", { id, removeMods: false })) },
    ];
  };
  const menuItems = (target: MenuTarget): MenuItem[] =>
    target.kind === "folder" ? folderItems(target.id) : modItems(checked.has(target.id) ? inOrder([...checked]) : [target.id]);

  // The resize handle: the drawer width is kept between visits.
  const resize = (e: PointerEvent<HTMLDivElement>) => {
    const box = body.current!.getBoundingClientRect();
    dragResize(e, (x) => Math.round(Math.max(DRAWER_MIN_PX, Math.min(box.right - x, box.width - LIST_MIN_PX))), setWidth, (w) => keepWidth(DRAWER_KEY, w));
  };

  const sel = inOrder([...checked]);
  /** Of the checked mods, those that name a repository GitHub can be asked about. One check runs at a time. */
  const selUpdatable = sel.filter((id) => byId.get(id)?.updatable);
  const checkingUpdates = modUpdates.checking.length > 0;
  const waiting = snap.mods.filter((m) => offered(modUpdates.found, m)).map((m) => m.id);
  const allUpdatable = snap.mods.filter((m) => m.updatable).map((m) => m.id);
  const askFolder = ask?.kind === "editFolder" || ask?.kind === "deleteFolder" ? folderOf(ask.id) : undefined;
  // The panel shows a selected mod, or the conflicts when a conflict icon opened them (never by itself);
  // with neither, the list takes the whole width.
  const addItems = (): MenuItem[] => [
    { label: t("app.mods.importZip"), icon: <ImportIcon />, run: () => pickAndImport(false) },
    { label: t("app.mods.importFolder"), icon: <FolderIcon />, run: () => pickAndImport(true) },
    { label: t("app.mods.browseStore"), icon: <StoreIcon />, run: () => go("store") },
  ];
  const panel = (view?.kind === "mod" && snap.mods.some((m) => m.id === view.id)) || view?.kind === "conflicts";
  const closeDrawer = () => setView(null);

  return (
    <div className="mods">
      <div className="head">
        {/* The profile as a choice, then the tools for its list: Sort and Create Folder as icons, Add as the main one.
            With other profiles to switch to, the profile opens a menu of them; with one, the profiles dialog. */}
        <button className="profile-btn" data-pop aria-haspopup={choose ? "menu" : "dialog"} aria-expanded={choose ? !!profileMenu : undefined}
          aria-label={`${t("app.mods.profile")}: ${snap.profile}`} data-tip-title={t("app.mods.profile")} data-tip={t("app.mods.profileHint")}
          onClick={(e) => (!choose ? setProfiles(true) : profileMenu ? setProfileMenu(null) : openProfileMenu(e.currentTarget))}
          onKeyDown={(e) => { if (choose && (e.key === "ArrowDown" || e.key === "ArrowUp")) { e.preventDefault(); openProfileMenu(e.currentTarget); } }}>
          {profileImage ? <Thumb image={profileImage} name={snap.profile} size="sm" /> : <span className="profile-chip"><ProfilesIcon /></span>}
          <span className="profile-name">{snap.profile}</span>
          {choose && <ChevronIcon />}
        </button>
        {snap.mods.length > 1 && (
          <button className="btn icon head-tool head-fold" onClick={openSort} aria-haspopup="dialog" aria-label={t("app.sort.title")} data-tip-title={t("app.sort.title")} data-tip={t("app.sort.hint")}>
            <SortIcon />
          </button>
        )}
        {allUpdatable.length > 0 && (
          <button className={checkingUpdates ? "btn icon head-tool head-fold busy" : "btn icon head-tool head-fold"} disabled={checkingUpdates} aria-busy={checkingUpdates} onClick={() => checkModUpdates(allUpdatable, names)}
            aria-label={t("app.mods.checkAllUpdates")} data-tip-title={t("app.mods.checkAllUpdates")} data-tip={t("app.mods.checkUpdatesHint")}>
            <UpdateIcon />
          </button>
        )}
        <button className="btn icon head-tool head-fold" onClick={() => setAsk({ kind: "newFolder", ids: [] })} aria-haspopup="dialog" aria-label={t("app.mods.createFolder")} data-tip-title={t("app.mods.createFolder")} data-tip={t("app.folder.newHint")}>
          <FolderAddIcon />
        </button>
        <button className="btn go head-tool head-fold" data-pop aria-haspopup="menu" aria-expanded={!!addMenu} aria-label={t("app.mods.add")} data-tip-title={t("app.mods.add")} data-tip={t("app.mods.addHint")}
          onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); setAddMenu({ x: r.left, y: r.bottom + 4 }); }}>
          <PlusIcon /><span className="label">{t("app.mods.addButton")}</span>
        </button>
        {waiting.length > 0 && (
          <button className="btn play head-update head-fold" onClick={() => updateMods(waiting, names)}
            aria-label={t("app.mods.updateAll", waiting.length)} data-tip-title={t("app.mods.updateAll", waiting.length)} data-tip={t("app.mods.updateAllHint")}>
            <UpArrowIcon /><span>{waiting.length}</span>
          </button>
        )}
        {/* In a very narrow window the tools above fold into this one menu. */}
        <button className={waiting.length > 0 ? "btn icon head-tool head-more play" : "btn icon head-tool head-more"} data-pop aria-haspopup="menu" aria-expanded={!!toolsMenu}
          aria-label={t("app.mods.tools")} data-tip={t("app.mods.tools")}
          onClick={(e) => { if (toolsMenu) return setToolsMenu(null); const r = e.currentTarget.getBoundingClientRect(); setToolsMenu({ x: r.left, y: r.bottom + 4 }); }}>
          <DropIcon />
        </button>
        <label className="search">
          <SearchIcon />
          <input ref={search} type="text" value={query} placeholder={t("app.mods.search")} aria-label={t("app.mods.search")} onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => e.key === "Escape" && setQuery("")} />
          {query && <button className="bare" onClick={() => setQuery("")} aria-label={t("app.mods.clearSearch")} data-tip={t("app.mods.clearSearch")}><CloseIcon /></button>}
        </label>
        <div className="head-actions">
          <button className={snap.deployed ? "btn icon head-tool danger" : "btn icon head-tool"} onClick={onPurge} disabled={locked} data-tip-title={t("app.action.purge")} data-tip={lockedWhy ?? t("app.action.purgeHint")} aria-label={t("app.action.purge")}>
            <PurgeIcon />
          </button>
          <button className={changesWaiting ? "btn icon head-tool head-deploy go" : "btn icon head-tool head-deploy"} onClick={onDeploy} disabled={locked} data-tip-title={t("app.action.deploy")}
            data-tip={lockedWhy ?? (changesWaiting ? t("app.action.deployWaiting") : t(`app.action.deploy${snap.changes ?? "UpToDate"}`))} aria-label={t("app.action.deploy")}>
            <DeployIcon />
          </button>
        </div>
      </div>
      <Problems snap={snap} />
      <div className="mods-body" ref={body} style={width ? { ["--drawer-w" as string]: `${width}px` } : undefined}>
        <section className={sel.length ? "list batched" : "list"}>
          <ModTable tree={searching ? null : tree} rows={rows} byId={byId} order={order} names={names} conflicts={shownConflicts}
            selected={view?.kind === "mod" ? view.id : null} checked={checked} onCheck={check}
            onSelect={(id) => setView({ kind: "mod", id })}
            onToggle={(ids, on) => run("set_enabled", { ids, on })}
            onConflicts={(focus) => setView({ kind: "conflicts", focus })}
            onRequires={(id) => setView({ kind: "mod", id, tab: "deps" })}
            onArrange={arrange}
            onCollapse={(id, collapsed) => run("edit_folder", { id, collapsed })}
            onLock={(id, locked) => run("edit_folder", { id, locked })}
            onMenu={(x, y, target) => setMenu({ x, y, target })}
            updates={modUpdates.found} onUpdate={(id) => setAsk({ kind: "update", id })} />
          {rows.length === 0 && searching && <p className="empty">{t("app.mods.noMatch")}</p>}
          {snap.mods.length === 0 && (
            <div className="list-empty">
              <h2 className="cap">{t("app.mods.emptyTitle")}</h2>
              <p className="muted">{(() => {
                // The Kit phrase links to the Store tab, which installs the Kit mods again.
                const [before, after = ""] = t("app.mods.emptyText", "%s").split("%s");
                return <>{before}<button className="link" onClick={() => go("store")}>{t("app.mods.emptyKit")}</button>{after}</>;
              })()}</p>
              <div className="row-btns">
                <button className="btn small" onClick={() => pickAndImport(false)}><ImportIcon />{t("app.mods.importZip")}</button>
                <button className="btn small" onClick={() => pickAndImport(true)}><FolderIcon />{t("app.mods.importFolder")}</button>
                <button className="btn small" onClick={() => go("store")}><StoreIcon />{t("app.mods.browseStore")}</button>
              </div>
            </div>
          )}
          {sel.length > 0 && (
            <div className="batch-dock">
              <div className="batch" role="toolbar" aria-label={t("app.mods.selection")}>
                <span className="batch-n">{t("app.mods.nChecked", sel.length)}</span>
                <span className="batch-sep" aria-hidden="true" />
                <button className="btn small icon" onClick={() => run("set_enabled", { ids: sel, on: true })} aria-label={t("app.menu.enable")} data-tip={t("app.menu.enable")}><SwitchOnIcon /></button>
                <button className="btn small icon" onClick={() => run("set_enabled", { ids: sel, on: false })} aria-label={t("app.menu.disable")} data-tip={t("app.menu.disable")}><SwitchOffIcon /></button>
                <button className={checkingUpdates ? "btn small icon gold busy" : "btn small icon gold"} disabled={!selUpdatable.length || checkingUpdates} aria-busy={checkingUpdates} aria-label={t("app.mods.checkUpdates")}
                  data-tip-title={t("app.mods.checkUpdates")} data-tip={selUpdatable.length ? t("app.mods.checkUpdatesHint") : t("app.mods.checkUpdatesNone")}
                  onClick={() => checkModUpdates(selUpdatable, names, { what: selUpdatable.length === 1 ? names.get(selUpdatable[0]) : undefined })}>
                  <UpdateIcon />
                </button>
                <span className="batch-sep" aria-hidden="true" />
                <button className="btn small icon danger" onClick={() => setAsk({ kind: "remove", ids: sel })} aria-label={t("app.menu.remove")} data-tip={t("app.menu.remove")}><TrashIcon /></button>
                <button className="bare batch-x" onClick={() => setChecked(new Set())} aria-label={t("app.mods.uncheck")} data-tip={t("app.mods.uncheck")}><CloseIcon /></button>
              </div>
            </div>
          )}
          {sorted && sel.length === 0 && (
            <div className="batch-dock">
              <div className="batch sort-done" role="status">
                <span className="batch-n">{tn("app.sort.done", sorted.count)}</span>
                <button className="btn small" onClick={() => undoSort(sorted)}>{t("app.sort.undo")}</button>
                <button className="bare batch-x" onClick={() => setSorted(null)} aria-label={t("app.close")} data-tip={t("app.close")}><CloseIcon /></button>
              </div>
            </div>
          )}
        </section>
        {panel && (
          <>
            <div className="split" role="separator" aria-orientation="vertical" aria-label={t("app.mods.resize")} onPointerDown={resize}
              onDoubleClick={() => { setWidth(0); try { localStorage.removeItem(DRAWER_KEY); } catch { /* fine */ } }} data-tip={t("app.mods.resizeHint")} />
            <Drawer view={view} mods={snap.mods} conflicts={shownConflicts} order={order} names={names} onOpen={(id) => setView({ kind: "mod", id })} onClose={closeDrawer} />
          </>
        )}
      </div>
      {/* Under the list: a word about the last launch, out of the way of the tools and the mods. */}
      <CrashBanner snap={snap} />
      {profiles && <ProfilesDialog snap={snap} onClose={() => setProfiles(false)} />}
      {sortPlan && (
        <SortDialog plan={sortPlan} name={(id) => names.get(id) ?? id} off={new Set(snap.mods.filter((m) => !m.on).map((m) => m.id))}
          onApply={() => applySort(sortPlan)} onClose={() => setSortPlan(null)} />
      )}
      {menu && <ContextMenu x={menu.x} y={menu.y} up={menu.up} items={menuItems(menu.target)} onClose={() => setMenu(null)} />}
      {profileMenu && choose && (
        <ContextMenu x={profileMenu.x} y={profileMenu.y} opener={profileMenu.opener} label={t("app.profiles.title")} onClose={() => setProfileMenu(null)} items={profileItems()} />
      )}
      {addMenu && <ContextMenu x={addMenu.x} y={addMenu.y} onClose={() => setAddMenu(null)} items={addItems()} />}
      {toolsMenu && (
        <ContextMenu x={toolsMenu.x} y={toolsMenu.y} label={t("app.mods.tools")} onClose={() => setToolsMenu(null)} items={[
          { label: t("app.mods.add"), icon: <PlusIcon />, sub: addItems() },
          ...(waiting.length > 0 ? [{ label: t("app.mods.updateAll", waiting.length), icon: <UpArrowIcon />, run: () => updateMods(waiting, names) }] : []),
          "sep",
          ...(snap.mods.length > 1 ? [{ label: t("app.sort.title"), icon: <SortIcon />, run: openSort }] : []),
          ...(allUpdatable.length > 0 ? [{ label: t("app.mods.checkAllUpdates"), icon: <UpdateIcon />, disabled: checkingUpdates, run: () => checkModUpdates(allUpdatable, names) }] : []),
          { label: t("app.mods.createFolder"), icon: <FolderAddIcon />, run: () => setAsk({ kind: "newFolder", ids: [] }) },
        ]} />
      )}
      {ask?.kind === "newFolder" && (
        <FolderDialog title={t("app.menu.newFolder")} confirm={t("app.folder.create")}
          color={FOLDER_COLORS[snap.folders.length % FOLDER_COLORS.length]} onCancel={() => setAsk(null)}
          onConfirm={(name, color) => { run("create_folder", { name, color, ids: ask.ids }); setAsk(null); setChecked(new Set()); }} />
      )}
      {ask?.kind === "editFolder" && askFolder && (
        <FolderDialog title={t("app.menu.editFolder")} confirm={t("app.save")} name={askFolder.name} color={askFolder.color} onCancel={() => setAsk(null)}
          onConfirm={(name, color) => { run("edit_folder", { id: askFolder.id, name, color }); setAsk(null); }} />
      )}
      {ask?.kind === "deleteFolder" && askFolder && (
        <DeleteFolder name={askFolder.name} color={askFolder.color} count={membersOf(askFolder.id).length} onCancel={() => setAsk(null)}
          onDelete={(removeMods) => { run("delete_folder", { id: askFolder.id, removeMods }); setAsk(null); }} />
      )}
      {ask?.kind === "update" && byId.get(ask.id) && <UpdateConfirm mod={byId.get(ask.id)!} to={offered(modUpdates.found, byId.get(ask.id)!) ?? ""} onDone={() => setAsk(null)} />}
      {ask?.kind === "remove" && (
        <Confirm title={ask.ids.length === 1 ? t("app.drawer.removeTitle", names.get(ask.ids[0]) ?? ask.ids[0]) : tn("app.mods.removeNTitle", ask.ids.length)}
          text={t("app.drawer.removeText")} confirm={t("app.drawer.remove")} onCancel={() => setAsk(null)}
          onConfirm={() => { run("remove_mods", { ids: ask.ids }); setAsk(null); if (view?.kind === "mod" && ask.ids.includes(view.id)) setView(null); }} />
      )}
    </div>
  );
}

function UpdateConfirm({ mod, to, onDone }: { mod: ModRow; to: string; onDone: () => void }) {
  const name = pick(mod.name, mod.id);
  const changelog = changelogUrl(mod.source);
  return (
    <Confirm title={t("app.mods.updateTitle", name)} text={t("app.mods.updateText", to, mod.version ?? t("app.mods.imported"))} confirm={t("app.mods.updateConfirm")} tone="go"
      onCancel={onDone} onConfirm={() => { onDone(); updateMod(mod.id, name); }}>
      {changelog && <button className="link link-row" onClick={() => openUrl(changelog).catch(() => {})}>{t("app.mods.updateChangelog")} <ExternalIcon /></button>}
    </Confirm>
  );
}
