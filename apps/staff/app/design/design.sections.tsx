// apps/staff/app/design/design.sections.tsx — the design page's parts, drawn the same way in every layout; each view
// file arranges them for its screen. Props in, callbacks out; no data access.
import { Receipt, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Modal } from "@fasolya/ui/components/Modal";
import { Input } from "@fasolya/ui/components/Input";
import { Tilt } from "@fasolya/ui/components/Tilt";
import { Panel } from "@fasolya/ui/components/Panel";
import { StatusPill, type Tone } from "@fasolya/ui/components/StatusPill";
import { formatMoney, type Language } from "@fasolya/ui/i18n";
import type { DesignState } from "./design.logic.ts";
import styles from "./design.module.css";

type T = (key: string) => string;

export function Stats({ t, language, columns }: { t: T; language: Language; columns: 1 | 2 | 3 }) {
  const cls = [styles.stats, columns === 2 && styles.statsTwo, columns === 1 && styles.statsOne].filter(Boolean).join(" ");
  return (
    <div className={cls}>
      <Tilt className={styles.card}><p className={styles.muted}>{t("open_bills")}</p><p className={`numeric ${styles.big}`}>12</p></Tilt>
      <Tilt className={styles.card}><p className={styles.muted}>{t("today")}</p><p className={`numeric ${styles.big}`}>{formatMoney(1845000, "IQD", 0, language)}</p></Tilt>
      <Tilt className={styles.card}><p className={styles.muted}>{t("waiting")}</p><p className={`numeric ${styles.big}`}>04:27</p></Tilt>
    </div>
  );
}

const LINES = [["grilled_chicken", 2, "done", 30000], ["lemon_mint", 3, "waiting", 9000], ["burger", 1, "out", 12000], ["tea", 1, "new", 1500]] as const;
const TONE: Record<(typeof LINES)[number][2], Tone> = { done: "secondary", waiting: "highlight", out: "danger", new: "primary" };

export function Bill({ t, language }: { t: T; language: Language }) {
  return (
    <Panel page="design" id="bill" title={t("table_5")} t={t} size={3}>
      <div className={styles.lines}>
        {LINES.map(([name, qty, status, price]) => (
          <div key={name} style={{ display: "contents" }}>
            <span>{t(name)} <span className={styles.secondary}>× {qty}</span></span>
            <span><StatusPill tone={TONE[status]} label={t(`status.${status}`)} /></span>
            <span className="numeric">{formatMoney(price, "IQD", 0, language)}</span>
          </div>
        ))}
      </div>
      <p className={styles.muted} style={{ marginTop: 14 }}>{t("waiter")}</p>
    </Panel>
  );
}

export function Actions({ t, s, touch }: { t: T; s: DesignState; touch: boolean }) {
  return (
    <Panel page="design" id="actions" title={t("actions.title")} t={t}>
      <div className={styles.row}>
        <Input className={styles.input} label={t("search")} touch={touch} />
        <Button variant="primary" touch={touch} data-help="send">{t("send")}</Button>
        <Button touch={touch} data-help="split">{t("split")}</Button>
        <Button variant="danger" touch={touch} loading={s.deleting} onClick={s.pretendDelete} data-help="delete">{t("delete")}</Button>
        <Button touch={touch} data-help="open-modal" onClick={(e) => s.openModal(e.currentTarget.getBoundingClientRect())}>{t("open_modal")}</Button>
      </div>
    </Panel>
  );
}

export function Modals({ t, s }: { t: T; s: DesignState }) {
  return (
    <>
      <Modal open={s.modal !== null} onClose={s.closeModal} title={t("modal.title")} icon={Receipt} context={t("title")}
        closeLabel={t("close")} origin={s.modal?.from}
        footer={<>
          <Button onClick={s.closeModal} data-help="close-modal">{t("close")}</Button>
          <Button variant="primary" data-help="open-sub-modal" onClick={(e) => s.openSubModal(e.currentTarget.getBoundingClientRect())}>{t("open_sub_modal")}</Button>
        </>}>
        <p>{t("modal.text")}</p>
      </Modal>
      <Modal open={s.subModal !== null} onClose={s.closeSubModal} title={t("sub.title")} icon={TriangleAlert} tone="danger"
        context={t("modal.title")} back={{ label: t("back"), onBack: s.closeSubModal }} closeLabel={t("close")} origin={s.subModal?.from}
        footer={<Button variant="primary" onClick={s.closeSubModal} data-help="close-modal">{t("close")}</Button>}>
        <p>{t("sub.text")}</p>
      </Modal>
    </>
  );
}
