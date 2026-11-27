// apps/staff/app/(restaurant)/floor/floor.sections.tsx — the Floor page's parts, as designed in parked/apple-design/ (owner,
// 2026-11-27); each view arranges them: the filter and the two actions in the top bar, the tables and takeaway bills as
// small white tiles on the page's grey (a coloured dot and the state, the bill's total), the legend under them, the chosen
// table in the details column (what its bill holds, Edit and Open bill), and the table window (ADD AND CHANGE IN A
// WINDOW). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Armchair, Pencil, Plus, ShoppingBag, Trash2, TriangleAlert } from "lucide-react";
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
import { errorKey, tileKey, type FloorState, type Tile } from "./floor.logic.ts";
import styles from "./floor.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: FloorState; touch: boolean };

const stateOf = (x: Tile) => (x.kind === "table" && !x.place.available ? "closed" : x.bill ? "busy" : "free");
const nameOf = (x: Tile, t: T, language: Language) => (x.kind === "table"
  ? t("table", { n: `${formatNumber(x.place.number, language)}${x.place.label ? ` ${x.place.label}` : ""}` })
  : t("takeaway_bill", { n: formatNumber(x.bill.id, language) }));

/** All, busy and free in the top bar, each with its count. */
export function FilterStrip({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  const tiles = (["all", "busy", "free"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="floor-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** Add table and Takeaway, small in the top bar (large screen, tablet); on the phone they sit in the bar under the thumb. */
export function FloorActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={touch ? styles.actionsTouch : styles.actions}>
      <Button touch={touch} className={touch ? undefined : styles.small} data-help="table-add"
        onClick={(e) => s.openTable(null, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("table.add")}</Button>
      <Button variant="primary" touch={touch} className={touch ? styles.grow : styles.small} data-help="takeaway" loading={s.opening === "takeaway"}
        onClick={() => void s.takeaway()}><Icon icon={ShoppingBag} />{t("takeaway")}</Button>
    </div>
  );
}

function TileCard({ t, language, s, x, phone }: Omit<P, "touch"> & { x: Tile; phone: boolean }) {
  const money = (n: number) => (s.base ? formatMoney(n, s.base.code, s.base.decimals, language) : "");
  const state = stateOf(x);
  const chosen = !phone && s.selected && tileKey(s.selected) === tileKey(x);
  const opening = s.opening === (x.kind === "table" ? x.place.id : -1);
  return (
    // a tap shows the table on the side (large screen, tablet); on the phone it opens its bill, as in the playground
    <button type="button" className={[styles.tile, styles[state], chosen && styles.chosen].filter(Boolean).join(" ")} data-help="table"
      aria-pressed={phone ? undefined : !!chosen} aria-busy={opening} disabled={phone && (state === "closed" || opening)}
      onClick={() => (phone ? void s.tap(x) : s.select(x))}>
      <span className={styles.number}>
        {x.kind === "table" ? `${formatNumber(x.place.number, language)}${x.place.label ? ` ${x.place.label}` : ""}` : <Icon icon={ShoppingBag} size={18} />}
      </span>
      <span className={styles.state}><i className={styles.dot} />
        {state === "closed" ? t("state.closed") : x.bill ? t("minutes", { n: formatNumber(s.minutesOpen(x.bill), language) }) : t("state.free")}
      </span>
      {x.kind === "takeaway" && <span className={styles.kind}>{t("takeaway")}</span>}
      {x.bill && <span className={`numeric ${styles.money}`}>{money(x.bill.finalTotal)}</span>}
    </button>
  );
}

/** The tables and the open takeaway bills, as small tiles; the section's name and count over them. */
export function TileGrid({ t, language, s, touch, phone = false }: P & { phone?: boolean }) {
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>
  );
  if (s.loading) return <div className={styles.grid}>{[0, 1, 2, 3, 4, 5].map((i) => <Skeleton key={i} height={92} radius={12} />)}</div>;
  if (s.tiles.length === 0) return <div className={styles.empty}><Icon icon={Armchair} /><p>{t(s.filter === "all" ? "empty.all" : `empty.${s.filter}`)}</p></div>;
  return (
    <>
      <div className={styles.area}>{t("tables_count", { n: formatNumber(s.tiles.length, language) })}</div>
      <div className={styles.grid}>
        <AnimatePresence mode="popLayout" initial={false}>
          {s.tiles.map((x, i) => (
            <ListRow key={tileKey(x)} index={i}><TileCard t={t} language={language} s={s} x={x} phone={phone} /></ListRow>
          ))}
        </AnimatePresence>
      </div>
    </>
  );
}

/** The colours' meaning, and what all open bills hold together (under the tiles, large screen and tablet). */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}>
      {(["busy", "free", "closed"] as const).map((k) => <span key={k} className={`${styles.state} ${styles[k]}`}><i className={styles.dot} />{t(`legend.${k}`)}</span>)}
      <span className={styles.legendTotal}>{t("legend.open_bills", { amount: s.base ? formatMoney(s.openBills, s.base.code, s.base.decimals, language) : "" })}</span>
    </div>
  );
}

/** The chosen table in the details column: its state, what its bill holds, Edit and Open bill. */
export function TableDetail({ t, language, s, touch }: P) {
  const x = s.selected;
  const money = (n: number) => (s.base ? formatMoney(n, s.base.code, s.base.decimals, language) : "");
  if (!x) return <aside className={styles.detail}><div className={styles.empty}><Icon icon={Armchair} /><p>{t("selected.none")}</p></div></aside>;
  const state = stateOf(x);
  const b = x.bill;
  const opening = s.opening === (x.kind === "table" ? x.place.id : -1);
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        <span className={styles.headSub}>{state === "closed" ? t("state.closed") : b
          ? t("open_for", { n: formatNumber(s.minutesOpen(b), language) }) : t("state.free")}</span>
        <b className={styles.headTitle}>{nameOf(x, t, language)}</b>
      </div>
      <div className={styles.lines}>
        <div className={styles.sec}>{t("now")}</div>
        {b ? (
          <>
            <div className={styles.row}>{t("paid")}<span className="numeric">{money(b.paid)}</span></div>
            <div className={styles.row}>{t("left")}<span className="numeric">{money(Math.max(0, b.finalTotal - b.paid))}</span></div>
          </>
        ) : <div className={styles.row}>{t(state === "closed" ? "detail.closed" : "detail.free")}</div>}
      </div>
      {b && <div className={styles.tot}><div className={styles.big}><span>{t("total")}</span><span className="numeric">{money(b.finalTotal)}</span></div></div>}
      <div className={styles.acts}>
        {x.kind === "table" && (
          <Button touch={touch} data-help="table-edit" onClick={(e) => s.openTable(x.place, e.currentTarget.getBoundingClientRect())}>
            <Icon icon={Pencil} />{t("table.edit")}</Button>
        )}
        <Button variant="primary" touch={touch} className={styles.grow} data-help="open-bill" disabled={state === "closed"} loading={opening}
          onClick={() => void s.tap(x)}>{t("open_bill")}</Button>
      </div>
    </aside>
  );
}

/** The table window: its number and label, open for guests or closed for repair, and Remove. */
export function TableWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const f = s.form;
  return (
    <Modal open={f !== null} onClose={s.closeTable} title={t(f?.place ? "table.edit" : "table.add")} icon={Armchair} context={t("title")}
      closeLabel={t("close")} origin={f?.from}
      footer={<div className={styles.windowActions}>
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
