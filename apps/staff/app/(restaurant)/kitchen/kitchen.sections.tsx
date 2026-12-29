// apps/staff/app/(restaurant)/kitchen/kitchen.sections.tsx — the Kitchen page's parts, as designed in parked/apple-design/
// (owner, 2026-11-27): the filter switch in the top bar, the tickets as white cards on the page's grey, one per table or
// takeaway order, oldest first, each dish a row with a round tick to tap when it is ready, and the count under them.
// Props in, callbacks out; no data access.
import { useViewOnly } from "@fasolya/ui/view-only";
import { AnimatePresence } from "motion/react";
import { BellRing, Check, ChefHat, TriangleAlert, Utensils, Volume2 } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Modal } from "@fasolya/ui/components/Modal";
import { Switch } from "@fasolya/ui/components/Switch";
import { Choice } from "@fasolya/ui/components/Choice";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { FLASH_SECONDS } from "./kitchen.alert.ts";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { elapsed, formatNumber, formatQuantity, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { LATE_MINUTES, type KitchenState, type Ticket } from "./kitchen.logic.ts";
import styles from "./kitchen.module.css";
import { retryHelps } from "@fasolya/services/errors";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: KitchenState; touch: boolean };

/** All, tables and takeaway in the top bar, each with how many tickets wait. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "tables", "takeaway"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="kitchen-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The menu sections this screen shows (owner, 2026-12-13): All, then each section the owner made; several can be on at
 *  once, each tap turns one on or off on this screen only, and All turns every one on (or off when all are on). Under the filter, above the tickets; not drawn before the business has two sections. */
export function SectionChips({ t, language, s }: Omit<P, "touch">) {
  if (s.sections.length === 0 && s.sectionsError) {
    return (
      <div className={styles.soundLine} role="alert">
        <span><Icon icon={TriangleAlert} size={15} /> {t(s.sectionsError)}</span>
        {retryHelps(s.sectionsError) && <Button data-help="obvious" viewOnlyOk onClick={s.retrySections}>{t("retry")}</Button>}
      </div>
    );
  }
  if (s.sections.length < 2) return null;
  return (
    <div className={styles.sections} role="group" aria-label={t("sections.label")}>
      <button type="button" className={styles.chip} aria-pressed={s.allShown} data-help="kitchen-sections"
        onClick={() => s.pickSection(null)}>{t("sections.all")}</button>
      {s.sections.map((x) => {
        const on = s.picked.has(x.id);
        return (
          <button key={x.id} type="button" className={`${styles.chip} ${on && s.allShown ? styles.chipIncluded : ""}`} aria-pressed={on} data-help="kitchen-sections"
            onClick={() => s.pickSection(x.id)}>{on && <Icon icon={Check} size={13} />}{pickText(x.name, language)}</button>
        );
      })}
    </div>
  );
}

function TicketCard({ t, language, s, x, touch }: P & { x: Ticket }) {
  const viewOnly = useViewOnly();   // a hybrid business on its cloud address changes nothing (shared/ui/view-only.ts)
  const wait = s.minutes(x.since);
  const late = wait >= LATE_MINUTES;
  return (
    // a ticket as in parked/apple-design/: its name and minutes on top (tinted when late), each dish a row with a round tick
    <article className={`${styles.ticket} ${late ? styles.late : ""}`}>
      <header className={styles.ticketHead}>
        <span className={styles.title}>{x.takeaway || x.placeNumber === null ? t("takeaway", { n: String(x.idBill) }) : t("table", { n: formatNumber(x.placeNumber, language) })}   {/* no table = takeaway (isTakeaway); a bill number is an id, so no thousands comma */}</span>
        <span className={styles.wait}>{elapsed(wait, t, language)}</span>
      </header>
      <ul className={styles.lines}>
        <AnimatePresence mode="popLayout" initial={false}>
          {x.lines.map((l, i) => (
            <ListRow key={l.id} index={i}>
              <li>
                <button type="button" className={`${styles.line} ${s.doing.has(l.id) ? styles.done : ""}`} data-help="dish-ready"
                  disabled={viewOnly || s.doing.has(l.id)} aria-busy={s.doing.has(l.id)} onClick={() => void s.done([l.id])}>
                  <span className={styles.tick}><Icon icon={Check} size={touch ? 14 : 12} /></span>
                  <b className="numeric">{formatQuantity(l.quantity, language)}×</b>
                  <span className={styles.lineText}>
                    <span className={styles.name}>{pickText(l.name, language)}</span>
                    {l.note && <span className={styles.note}>{l.note}</span>}
                  </span>
                </button>
              </li>
            </ListRow>
          ))}
        </AnimatePresence>
      </ul>
      <Button touch={touch} className={styles.allReady} data-help="ticket-ready"
        disabled={x.lines.every((l) => s.doing.has(l.id))} onClick={() => s.done(x.lines.map((l) => l.id))}>{t("all_ready")}</Button>
    </article>
  );
}

/** Under the tickets (large screen): how many tickets and dishes are left, and what the tint means. */
export function Legend({ t, language, s }: Omit<P, "touch">) {
  const dishes = s.tickets.reduce((a, x) => a + x.lines.reduce((b, l) => b + l.quantity, 0), 0);
  return (
    <div className={styles.legend}>
      <span>{t("legend.tickets", { n: formatNumber(s.tickets.length, language) })} · {t("legend.dishes", { n: formatNumber(dishes, language) })}</span>
      <span className={styles.legendLate}><i className={styles.dot} />{t("legend.late", { n: formatNumber(LATE_MINUTES, language) })}</span>
    </div>
  );
}

/** Every ticket still cooking, oldest first, as many columns as the screen has room for. */
export function Tickets({ t, language, s, touch }: P) {
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      {retryHelps(s.loadError) && <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button>}</div>
  );
  if (s.loading) return <div className={styles.grid}>{[0, 1, 2].map((i) => <Skeleton key={i} height={200} radius={12} />)}</div>;
  if (s.tickets.length === 0) return (
    <div className={styles.empty}><Icon icon={s.filter === "all" ? ChefHat : Utensils} /><p>{t(s.noSection ? "sections.none" : "empty")}</p></div>
  );
  return (
    <div className={styles.grid}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.tickets.map((x, i) => <ListRow key={x.idBill} index={i}><TicketCard t={t} language={language} s={s} x={x} touch={touch} /></ListRow>)}
      </AnimatePresence>
    </div>
  );
}

/** The new-order alert's button, before the "?" in the top bar: opens its window (kitchen.alert.ts). */
export function AlertButton({ t, s }: Pick<P, "t" | "s">) {
  const label = t("alert.title");
  return (
    <button type="button" className={styles.headIcon} data-help="kitchen-alert" aria-label={label} title={label}
      onClick={(e) => s.openAlert(e.currentTarget.getBoundingClientRect())}>
      <Icon icon={BellRing} size={16} /></button>
  );
}

/** Until the browser allows sound on this page: one line and the tap it waits for. */
export function SoundLine({ t, s, touch }: Omit<P, "language">) {
  return (
    <Reveal show={s.soundBlocked}>
      <div className={styles.soundLine}>
        <span>{t("sound.blocked")}</span>
        <Button touch={touch} data-help="kitchen-sound-on" viewOnlyOk onClick={() => s.turnOnSound()}>
          <Icon icon={Volume2} />{t("sound.on")}</Button>
      </div>
    </Reveal>
  );
}

/** The soft flash over the whole screen for a new order; taps go through it. */
export function Flash({ s }: Pick<P, "s">) {
  if (!s.flashing) return null;
  return <div key={s.flashing} className={styles.flash} style={{ animationDuration: `${s.alert.seconds}s` }} aria-hidden />;
}

/** The alert's window: sound, flash and how long it lasts, remembered on this device, and Try it. */
export function AlertWindow({ t, language, s, touch }: P) {
  const a = s.alert;
  return (
    <Modal help={null} open={s.alertWindow !== false} onClose={s.closeAlert} title={t("alert.title")}
      icon={BellRing} context={t("title")} closeLabel={t("close")} origin={s.alertWindow || null}
      footer={<div className={styles.windowActions}>
        <Button variant="primary" touch={touch} data-help="kitchen-alert-test" viewOnlyOk onClick={() => s.tryAlert()}>{t("alert.test")}</Button>
      </div>}>
      <div className={styles.form}>
        <Switch on={a.sound} label={t("alert.sound")} touch={touch} viewOnlyOk data-help="kitchen-alert-sound" onChange={(on) => s.setAlert({ sound: on })} />
        <Switch on={a.flash} label={t("alert.flash")} touch={touch} viewOnlyOk data-help="kitchen-alert-flash" onChange={(on) => s.setAlert({ flash: on })} />
        <Reveal show={a.flash}>
          <Choice segmented fill touch={touch} label={t("alert.seconds")} value={a.seconds} data-help="kitchen-alert-seconds"
            options={FLASH_SECONDS.map((n) => ({ id: n, label: t("alert.secs", { n: formatNumber(n, language) }) }))}
            onPick={(n) => s.setAlert({ seconds: n })} />
        </Reveal>
      </div>
    </Modal>
  );
}
