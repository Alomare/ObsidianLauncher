// War backups in the sync gist on GitHub: the wars hosted here go up when they change (every 10
// minutes, Settings `warBackup`), or now from here. Restore hands a backup to the frame's import, which
// makes a new war from it.
import { useEffect, useState } from "react";
import { call, errorText } from "../api";
import { withTask } from "../busy";
import { ensureScope, hasScope, useGitHub } from "../github";
import { language, t } from "../i18n";
import { CloseIcon, HistoryIcon, ImportIcon, TrashIcon } from "../Icons";
import { Modal } from "../Modal";
import { notify } from "../notices";
import { updateSettings, useAppSettings } from "../settings";
import { PadGlyph } from "../pad/PadGlyph";

export type Backup = { id: string; name: string; backedUp: string; warTime: number; season: number };
type BackupRun = { uploaded: string[]; url: string | null; at: string | null };

const when = (iso: string) => {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : d.toLocaleString(language(), { dateStyle: "medium", timeStyle: "short" });
};

export function BackupsDialog({ canRestore, onRestore, onClose }: { canRestore: boolean; onRestore: (text: string, name: string) => void; onClose: () => void }) {
  const { account } = useGitHub();
  const gist = hasScope(account, "gist");
  const settings = useAppSettings();
  const [list, setList] = useState<Backup[] | null>(null);

  useEffect(() => {
    if (!gist) return;
    let live = true;
    call<Backup[]>("commander_backups").then((l) => live && setList(l), (e) => { if (live) { setList([]); notify("error", errorText(e)); } });
    return () => { live = false; };
  }, [gist]);

  const backUp = async () => {
    try {
      const r = await withTask(t("app.commander.backingUp"), () => call<BackupRun>("commander_back_up"));
      notify("info", t("app.commander.backedUp", String(r.uploaded.length)));
      setList(await call<Backup[]>("commander_backups"));
    } catch (e) { notify("error", errorText(e)); }
  };
  const restore = async (b: Backup) => {
    try {
      const text = await withTask(t("app.commander.restoring"), () => call<string>("commander_backup_read", { id: b.id }));
      onRestore(text, b.name);
    } catch (e) { notify("error", errorText(e)); }
  };
  const remove = async (b: Backup) => {
    try {
      setList(await withTask(t("app.commander.backupRemoving"), () => call<Backup[]>("commander_backup_remove", { id: b.id })));
    } catch (e) { notify("error", errorText(e)); }
  };

  const auto = settings?.warBackup ?? true;
  return (
    <Modal className="modal cmd-backups" label={t("app.commander.backups")} onClose={onClose}>
      <div className="head">
        <h2 className="cap"><HistoryIcon />{t("app.commander.backups")}</h2>
        <button data-pad-back className="bare close" onClick={onClose} aria-label={t("app.close")} data-tip={t("app.close")}><CloseIcon /><PadGlyph role="east" /></button>
      </div>
      {!gist ? (
        <>
          <p className="muted lead">{t("app.commander.backupsNeedGist")}</p>
          <div className="modal-foot">
            <button className="btn play" onClick={() => ensureScope("gist")}>{account ? t("app.account.allow") : t("app.account.signIn")}</button>
          </div>
        </>
      ) : (
        <>
          <div className="cmd-backup-auto">
            <div className="guard-text">
              <span className="name">{t("app.commander.backupAuto")}</span>
              <span className="muted">{t("app.commander.backupAutoHint")}</span>
            </div>
            <button role="switch" aria-checked={auto} aria-label={t("app.commander.backupAuto")} className={auto ? "sw on" : "sw"}
              onClick={() => void updateSettings({ warBackup: !auto })} />
          </div>
          <ul className="cmd-backup-list">
            {list === null && <li className="muted">{t("app.account.loading")}</li>}
            {list?.length === 0 && <li className="muted">{t("app.commander.backupNone")}</li>}
            {list?.map((b) => (
              <li key={b.id} className="cmd-backup">
                <div className="guard-text">
                  <span className="name">{b.name}</span>
                  <span className="muted">{t("app.commander.backupLine", String(b.season), String(Math.round(b.warTime)), when(b.backedUp))}</span>
                </div>
                <button className="btn small" disabled={!canRestore} onClick={() => void restore(b)}
                  data-tip={canRestore ? t("app.commander.restoreHint") : t("app.commander.restoreNeedsList")}><ImportIcon />{t("app.commander.restore")}</button>
                <button className="bare" onClick={() => void remove(b)} aria-label={t("app.commander.backupRemove", b.name)} data-tip={t("app.commander.backupRemove", b.name)}><TrashIcon /></button>
              </li>
            ))}
          </ul>
          <div className="modal-foot">
            <button className="btn" onClick={() => void backUp()}>{t("app.commander.backupNow")}</button>
          </div>
        </>
      )}
    </Modal>
  );
}
