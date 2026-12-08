// apps/staff/app/design/design.sections.tsx — the design page's parts, as designed in parked/apple-design/studio.html
// (owner, 2026-11-27): every kind of part the pages are built from, each in a small card of its own (buttons, switches and
// choices, chips, statuses, a field, a window, the colours), the same on every device; and the windows "A window" opens.
// Props in, callbacks out; no data access.
import type { ReactNode } from "react";
import { m } from "motion/react";
import { Receipt, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Modal } from "@fasolya/ui/components/Modal";
import { Input } from "@fasolya/ui/components/Input";
import { StatusPill } from "@fasolya/ui/components/StatusPill";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import type { DesignState } from "./design.logic.ts";
import styles from "./design.module.css";
import { designWindows } from "./design.help.ts";

type T = (key: string) => string;
type P = { t: T; s: DesignState; touch: boolean };

/** One card: its small title, then the parts it shows. */
function Card({ title, index, children }: { title: string; index: number; children: ReactNode }) {
  return (
    <m.section className={styles.card} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: index * 0.035, duration: 0.22 }}>
      <h2 className={styles.cardTitle}>{title}</h2>
      <div className={styles.parts}>{children}</div>
    </m.section>
  );
}

// the colours every page uses: the accent, the green, the highlight, the second text colour and the grey fill
const SWATCHES = ["--accent-primary", "--accent-secondary", "--accent-highlight", "--text-secondary", "--bg-canvas"];

/** Every card, in the studio's order. */
export function Cards({ t, s, touch }: P) {
  return (
    <div className={styles.cards}>
      <Card index={0} title={t("card.buttons")}>
        <Button variant="primary" touch={touch} data-help="send">{t("button.main")}</Button>
        <Button touch={touch} data-help="split">{t("button.other")}</Button>
        <Button variant="danger" touch={touch} loading={s.deleting} onClick={s.pretendDelete} data-help="delete">{t("button.danger")}</Button>
        <Button variant="primary" touch={touch} disabled data-help="off">{t("button.off")}</Button>
      </Card>
      <Card index={1} title={t("card.choices")}>
        <TileStrip label={t("card.choices")} data-help="choice" tiles={["one", "two", "three"].map((id) => ({ id, label: t(`choice.${id}`) }))}
          selected={s.choice} onPick={(id) => s.setChoice(String(id))} />
        <Switch on={s.on} label={t("switch")} hideLabel touch={touch} data-help="switch" onChange={s.setOn} />
        <Switch on={!s.on} label={t("switch")} hideLabel touch={touch} data-help="switch" onChange={(v) => s.setOn(!v)} />
      </Card>
      <Card index={2} title={t("card.chips")}>
        {["grill", "drinks", "salads", "desserts"].map((id, i) => <span key={id} className={`${styles.chip} ${i === 0 ? styles.chipOn : ""}`}>{t(`chip.${id}`)}</span>)}
      </Card>
      <Card index={3} title={t("card.badges")}>
        <StatusPill tone="secondary" label={t("badge.sent")} /><StatusPill tone="primary" label={t("badge.new")} />
        <StatusPill tone="danger" label={t("badge.out")} /><StatusPill tone="highlight" label={t("badge.expired")} />
      </Card>
      <Card index={4} title={t("card.field")}>
        <Input className={styles.field} label={t("field.name")} touch={touch} />
      </Card>
      <Card index={5} title={t("card.window")}>
        <Button touch={touch} data-help="open-modal" onClick={(e) => s.openModal(e.currentTarget.getBoundingClientRect())}>{t("open_modal")}</Button>
      </Card>
      <Card index={6} title={t("card.colours")}>
        {SWATCHES.map((v) => <span key={v} className={styles.swatch} style={{ background: `var(${v})` }} title={v} />)}
      </Card>
    </div>
  );
}

export function Modals({ t, s }: { t: T; s: DesignState }) {
  return (
    <>
      <Modal help={{ of: designWindows.windows.modal, t }} open={s.modal !== null} onClose={s.closeModal} title={t("modal.title")} icon={Receipt} context={t("title")}
        closeLabel={t("close")} origin={s.modal?.from}
        footer={<>
          <Button onClick={s.closeModal} data-help="obvious">{t("close")}</Button>
          <Button variant="primary" data-help="open-sub-modal" onClick={(e) => s.openSubModal(e.currentTarget.getBoundingClientRect())}>{t("open_sub_modal")}</Button>
        </>}>
        <p>{t("modal.text")}</p>
      </Modal>
      <Modal help={{ of: designWindows.windows.sub, t }} open={s.subModal !== null} onClose={s.closeSubModal} title={t("sub.title")} icon={TriangleAlert} tone="danger"
        context={t("modal.title")} back={{ label: t("back"), onBack: s.closeSubModal }} closeLabel={t("close")} origin={s.subModal?.from}
        footer={<Button variant="primary" onClick={s.closeSubModal} data-help="obvious">{t("close")}</Button>}>
        <p>{t("sub.text")}</p>
      </Modal>
    </>
  );
}
