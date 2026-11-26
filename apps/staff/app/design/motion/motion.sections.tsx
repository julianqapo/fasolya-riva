// apps/staff/app/design/motion/motion.sections.tsx — the motion page's parts, the same in every layout; each view file
// arranges them for its screen. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { X } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { StatusPill, type Tone } from "@fasolya/ui/components/StatusPill";
import { AnimatedNumber } from "@fasolya/ui/components/AnimatedNumber";
import { Loading, Skeleton } from "@fasolya/ui/components/Skeleton";
import { Tilt } from "@fasolya/ui/components/Tilt";
import { Panel } from "@fasolya/ui/components/Panel";
import { formatMoney, type Language } from "@fasolya/ui/i18n";
import type { MotionState, Status } from "./motion.logic.ts";
import styles from "./motion.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: MotionState; touch: boolean };
const TONE: Record<Status, Tone> = { new: "primary", waiting: "highlight", done: "secondary" };

/** The bill: rows that slide in, leave, reorder; statuses that cross-fade; the total that counts. On tablet and
 *  desktop it takes the free height and its rows scroll inside it, while its buttons stay in view below them. */
export function Lines({ t, language, s, touch, withButtons = true }: P & { withButtons?: boolean }) {
  const money = (n: number) => formatMoney(n, "IQD", 0, language);
  return (
    <Panel page="design/motion" id="lines" title={t("lines.title")} t={t} grow
      actions={<span className={styles.total}>{t("total")} <AnimatedNumber value={s.total} format={money} /></span>}
      footer={withButtons && <>
        <Button variant="primary" touch={touch} onClick={s.add} data-help="add">{t("add")}</Button>
        <Button touch={touch} onClick={s.addMany} data-help="add-many">{t("add_many")}</Button>
        <Button touch={touch} onClick={s.sort} data-help="sort">{t("sort")}</Button>
      </>}>
      <div className={styles.lines}>
        <AnimatePresence mode="popLayout" initial={false}>
          {s.lines.map((l) => (
            <ListRow key={l.id} fresh={l.fresh} index={l.index} className={styles.line}>
              <span className={styles.name}>{t(`item.${l.item}`)} <span className={styles.secondary}>× {l.qty}</span>
                <span className={`numeric ${styles.priceUnder}`}>{money(l.price * l.qty)}</span></span>
              <StatusPill tone={TONE[l.status]} label={t(`status.${l.status}`)} onClick={() => s.nextStatus(l.id)} data-help="status" />
              <span className={`numeric ${styles.price}`}>{money(l.price * l.qty)}</span>
              <button type="button" className={styles.remove} aria-label={t("remove_item", { item: t(`item.${l.item}`) })}
                data-help="remove" onClick={() => s.remove(l.id)}><Icon icon={X} /></button>
            </ListRow>
          ))}
        </AnimatePresence>
        {s.lines.length === 0 && <p className={styles.muted}>{t("empty")}</p>}
      </div>
    </Panel>
  );
}

/** A message (toast) and a text field with its floating label. */
export function Messages({ t, s, touch }: P) {
  return (
    <Panel page="design/motion" id="messages" title={t("messages.title")} t={t}>
      <div className={styles.stack}>
        <Input label={t("note")} touch={touch} />
        <div className={styles.row}><Button touch={touch} onClick={s.showMessage} data-help="message">{t("show_message")}</Button></div>
      </div>
    </Panel>
  );
}

/** Loading: placeholders the shape of the numbers, then the numbers fade in. */
export function Reload({ t, language, s, touch }: P) {
  const stat = (label: string, value: string) => (
    <Tilt className={styles.stat}><p className={styles.muted}>{label}</p><p className={`numeric ${styles.big}`}>{value}</p></Tilt>
  );
  const placeholder = (
    <div className={styles.stats}>
      {[0, 1].map((i) => <div key={i} className={styles.stat}><Skeleton width="50%" height={14} /><Skeleton width="70%" height={30} /></div>)}
    </div>
  );
  return (
    <Panel page="design/motion" id="loading" title={t("loading.title")} t={t}>
      <Loading loading={s.loading} label={t("loading.label")} placeholder={placeholder}>
        <div className={styles.stats}>{stat(t("open_bills"), "12")}{stat(t("today"), formatMoney(1845000, "IQD", 0, language))}</div>
      </Loading>
      <div className={styles.row} style={{ marginTop: 14 }}><Button touch={touch} onClick={s.reload} loading={s.loading} data-help="reload">{t("reload")}</Button></div>
    </Panel>
  );
}
