// apps/staff/app/(restaurant)/floor/floor.sections.tsx — the Floor page's parts, the same in every layout; each view arranges
// them: the filter tiles on the header band, the tables and takeaway bills as cards, the bottom actions, and the table
// window (ADD AND CHANGE IN A WINDOW). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Armchair, Clock, Pencil, Plus, ShoppingBag, Trash2, TriangleAlert, Wrench } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import { errorKey, type FloorState, type Tile } from "./floor.logic.ts";
import styles from "./floor.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: FloorState; touch: boolean };

/** All, busy and free on the header band, each with its count. */
export function FilterStrip({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  const tiles = (["all", "busy", "free"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="floor-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The share of a bill already paid, as a ring around the table's number: full when it is paid. */
function PaidRing({ share }: { share: number }) {
  const C = 2 * Math.PI * 30;
  return (
    <svg viewBox="0 0 68 68" className={styles.ringSvg} aria-hidden>
      <circle cx="34" cy="34" r="30" className={styles.ringTrack} />
      <circle cx="34" cy="34" r="30" className={styles.ringFill} strokeDasharray={C} strokeDashoffset={C * (1 - share)} transform="rotate(-90 34 34)" />
    </svg>
  );
}

function TileCard({ t, language, s, x }: Omit<P, "touch"> & { x: Tile }) {
  const money = (n: number) => (s.base ? formatMoney(n, s.base.code, s.base.decimals, language) : "");
  const bill = x.bill;
  const closed = x.kind === "table" && !x.place.available;
  const state = closed ? "closed" : bill ? "busy" : "free";
  const name = x.kind === "table" ? `${formatNumber(x.place.number, language)}${x.place.label ? ` ${x.place.label}` : ""}` : "";
  const opening = s.opening === (x.kind === "table" ? x.place.id : -1);
  return (
    <div className={`${styles.card} ${styles[state]}`}>
      <button type="button" className={styles.cardMain} data-help="table" disabled={closed || opening} aria-busy={opening}
        onClick={() => void s.tap(x)}>
        <span className={styles.badge}>
          {bill && bill.finalTotal > 0 && <PaidRing share={Math.min(1, bill.paid / bill.finalTotal)} />}
          {x.kind === "table" ? <strong className={styles.number}>{name}</strong> : <Icon icon={ShoppingBag} size={26} />}
        </span>
        <span className={styles.cardText}>
          <span className={styles.cardTitle}>{x.kind === "table" ? t("table", { n: name }) : t("takeaway_bill", { n: formatNumber(x.bill.id, language) })}</span>
          <span className={styles.cardMeta}>
            {closed ? <><Icon icon={Wrench} size={14} />{t("state.closed")}</>
              : bill ? <><Icon icon={Clock} size={14} />{t("minutes", { n: formatNumber(s.minutesOpen(bill), language) })}</>
              : <><Icon icon={Armchair} size={14} />{t("state.free")}</>}
          </span>
          {bill && <span className={`numeric ${styles.total}`}>{money(bill.finalTotal)}</span>}
        </span>
      </button>
      {x.kind === "table" && (
        <button type="button" className={styles.edit} aria-label={t("table.edit")} title={t("table.edit")} data-help="table-edit"
          onClick={(e) => s.openTable(x.place, e.currentTarget.getBoundingClientRect())}><Icon icon={Pencil} size={16} /></button>
      )}
    </div>
  );
}

/** The tables and the open takeaway bills, as cards. */
export function TileGrid({ t, language, s, touch }: P) {
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>
  );
  if (s.loading) return <div className={styles.grid}>{[0, 1, 2, 3, 4, 5].map((i) => <Skeleton key={i} height={150} radius={24} />)}</div>;
  if (s.tiles.length === 0) return <div className={styles.empty}><Icon icon={Armchair} /><p>{t(s.filter === "all" ? "empty.all" : `empty.${s.filter}`)}</p></div>;
  return (
    <div className={styles.grid}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.tiles.map((x, i) => (
          <ListRow key={x.kind === "table" ? `p${x.place.id}` : `b${x.bill.id}`} index={i}><TileCard t={t} language={language} s={s} x={x} /></ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Takeaway (a bill with no table) and Add table: the page's two actions. */
export function FloorActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.actions}>
      <Button touch={touch} data-help="table-add" onClick={(e) => s.openTable(null, e.currentTarget.getBoundingClientRect())}>
        <Icon icon={Plus} />{t("table.add")}</Button>
      <Button variant="primary" touch={touch} className={styles.grow} data-help="takeaway" loading={s.opening === "takeaway"}
        onClick={() => void s.takeaway()}><Icon icon={ShoppingBag} />{t("takeaway")}</Button>
    </div>
  );
}

/** The table window: its number and label, open for guests or closed for repair, and Remove. */
export function TableWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const f = s.form;
  return (
    <Modal open={f !== null} onClose={s.closeTable} title={t(f?.place ? "table.edit" : "table.add")} icon={Armchair} context={t("title")}
      closeLabel={t("close")} origin={f?.from}
      footer={<div className={styles.actions}>
        {f?.place && <Button variant="quietDanger" touch={touch} data-help="table-remove" disabled={s.busy} onClick={() => void s.saveTable(true)}>
          <Icon icon={Trash2} />{t("remove")}</Button>}
        <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="table-save" onClick={() => void s.saveTable()}>
          {t(f?.place ? "save" : "table.add")}</Button>
      </div>}>
      {f && (
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("field.number")} touch={touch} inputMode="numeric" dir="ltr" value={f.number} onChange={(e) => s.setField("number", e.target.value)} />
            <Input label={t("field.label")} touch={touch} maxLength={10} value={f.label} onChange={(e) => s.setField("label", e.target.value)} />
          </div>
          <p className={styles.hint}>{t("field.label_hint")}</p>
          {f.place && <Switch on={f.available} label={t("field.available")} touch={touch} data-help="table-available"
            onChange={(on) => s.setField("available", on)} />}
          {f.place && <p className={styles.hint}>{t(f.available ? "field.available_on" : "field.available_off")}</p>}
          <Reveal show={!!s.problem} gap={14}>
            <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p>
          </Reveal>
        </div>
      )}
    </Modal>
  );
}
