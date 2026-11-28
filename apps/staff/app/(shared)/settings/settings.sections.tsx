// apps/staff/app/(shared)/settings/settings.sections.tsx — the Settings page's parts and windows, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): + Currency at the end of the top bar; the currencies as the shared
// Table (Currency, Symbol, Decimals, Rate, and Base or Off; sorted by the heading tapped, 50 at a time), on the tablet and
// phone a list; "3 of 3 currencies" under it; closing the business set apart at the foot, in red; the currency picked in
// the detail column (its symbol, decimals and rate, "Taken at the counter" saved at once; Remove, Set rate, Edit); and the
// windows (add or edit a currency, remove one, its rate, close the business). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, ArrowLeftRight, ChevronLeft, ChevronRight, Coins, DoorClosed, Plus, Trash2, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import type { SettingsCurrency } from "@fasolya/services/settings";
import { errorKey, type SettingsState } from "./settings.logic.ts";
import styles from "./settings.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SettingsState; touch: boolean };

/** "1 USD = 1,310 IQD": the rate the way it is read, the stronger currency on the left. */
function rateLine(t: T, language: Language, code: string, baseCode: string, rate: number) {
  return rate >= 1 ? t("rate_line", { a: code, n: formatNumber(rate, language, rate % 1 ? 2 : 0), b: baseCode })
    : t("rate_line", { a: baseCode, n: formatNumber(1 / rate, language, 2), b: code });
}
const rateText = (t: T, language: Language, s: SettingsState, c: SettingsCurrency) =>
  (c.isBase ? t("base_short") : c.rate && s.base ? rateLine(t, language, c.code, s.base.code, c.rate) : t("no_rate_short"));

/** + Currency: small, at the end of the top bar (the phone: under the large title). */
export function AddCurrency({ t, s }: Pick<P, "t" | "s">) {
  return <Button variant="primary" className={styles.small} data-help="currency-add" disabled={s.loading}
    onClick={(e) => s.open({ kind: "currency", currency: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("add_short")}</Button>;
}

const columns = (t: T): Column[] => [{ id: "code", label: t("col.currency"), sortable: true }, { id: "symbol", label: t("col.symbol"), sortable: true },
  { id: "decimals", label: t("col.decimals"), end: true, sortable: true }, { id: "rate", label: t("col.rate"), end: true, sortable: true },
  { id: "state", label: "" }];
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
}
const badge = (t: T, c: SettingsCurrency) => (c.isBase ? <span className={styles.badgeOn}>{t("base_short")}</span>
  : c.isActive ? null : <span className={styles.badgeOff}>{t("off")}</span>);

/** The large screen: the currencies in the shared Table, as designed. */
export function CurrencyTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.list.map((c) => (
        <tr key={c.id} className={c.isActive ? "" : styles.faded} data-help="currency" aria-selected={s.current?.id === c.id} tabIndex={0}
          onClick={() => s.pick(c.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(c.id); } }}>
          <td><b className={styles.cellName} dir="ltr">{c.code}</b></td>
          <td>{c.symbol}</td>
          <td className={`numeric ${styles.r}`}>{formatNumber(c.decimals, language)}</td>
          <td className={`numeric ${styles.r}`}>{rateText(t, language, s, c)}</td>
          <td className={styles.r}>{badge(t, c)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same currencies as one rounded list, its sort and "3 of 3" above it. */
export function CurrencyList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.list.map((c, i) => (
            <ListRow key={c.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === c.id ? styles.sel : ""} ${c.isActive ? "" : styles.faded}`}
                data-help="currency" aria-pressed={chosen ? s.current?.id === c.id : undefined} onClick={() => s.pick(c.id)}>
                <span className={styles.rowText}><b className={styles.cellName} dir="ltr">{c.code} {c.symbol}</b>
                  <span className={styles.subCell}>{rateText(t, language, s, c)}</span></span>
                {badge(t, c)}
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span></div>;
}

/** Closing the business: set apart at the foot, in red, with what it means. */
export function DangerZone({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.danger}>
      <div className={styles.inset}>
        <div className={styles.dangerRow}>
          <span className={styles.rowText}><b className={styles.dangerTitle}>{t("close.button")}</b><span className={styles.subCell}>{t("close.keep_short")}</span></span>
          <Button variant="danger" touch={touch} data-help="close-business" onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}>
            {t("close.button")}</Button>
        </div>
      </div>
    </div>
  );
}

/** The currency picked, in the detail column (on the phone, its own screen with Back). */
export function CurrencyDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Coins} /><p>{t("pick")}</p></div>}</aside>;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <button type="button" className={styles.back} data-help="back" onClick={() => s.pick(null)}>
          <Icon icon={back.rtl ? ArrowRight : ArrowLeft} size={16} />{t("title")}</button>}
        <span className={styles.headSub}>{t(c.isBase ? "state.base" : c.isActive ? "state.on" : "state.off")}</span>
        <b className={styles.headTitle} dir="ltr">{c.code} {c.symbol}</b>
      </div>
      <div className={styles.lines}>
        <div className={styles.line}><span className={styles.key}>{t("col.symbol")}</span><b>{c.symbol}</b></div>
        <div className={styles.line}><span className={styles.key}>{t("col.decimals")}</span><b className="numeric">{formatNumber(c.decimals, language)}</b></div>
        <div className={styles.line}><span className={styles.key}>{t("col.rate")}</span>
          <b className="numeric">{c.isBase ? t("all_totals", { code: c.code }) : c.rate && s.base ? rateLine(t, language, c.code, s.base.code, c.rate) : t("no_rate_short")}</b></div>
        <div className={styles.line}>
          <Switch on={c.isActive} label={t("field.offered")} touch={touch} data-help="currency-offered" disabled={c.isBase || s.saving}
            onChange={(on) => void s.setOffered(c, on)} className={styles.switchRow} />
        </div>
      </div>
      <div className={styles.acts}>
        {!c.isBase && <Button variant="danger" touch={touch} data-help="currency-delete"
          onClick={(e) => s.open({ kind: "remove", currency: c }, e.currentTarget.getBoundingClientRect())}>{t("remove")}</Button>}
        {!c.isBase && <Button touch={touch} data-help="currency-rate" onClick={(e) => s.open({ kind: "rate", currency: c }, e.currentTarget.getBoundingClientRect())}>
          {t("set_rate")}</Button>}
        <Button variant="primary" touch={touch} data-help="currency-edit" onClick={(e) => s.open({ kind: "currency", currency: c }, e.currentTarget.getBoundingClientRect())}>
          {t("edit")}</Button>
      </div>
    </aside>
  );
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p></Reveal>;
}

export function SettingsWindows({ t, s, touch }: P) {
  const w = s.win;
  const cw = w?.kind === "currency" ? w : null;
  const rw = w?.kind === "rate" ? w : null;
  const xw = w?.kind === "remove" ? w : null;
  const base = s.base?.code ?? "";
  return (
    <>
      <Modal open={!!cw} onClose={s.close} title={cw?.currency ? t("edit_title", { code: cw.currency.code }) : t("add_currency")} icon={Coins} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="currency-save" onClick={() => void s.saveCurrency()}>
          {t(cw?.currency ? "save" : "add_currency")}</Button>}>
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("field.code")} touch={touch} dir="ltr" maxLength={3} autoCapitalize="characters" value={s.form.code} onChange={(e) => s.setForm("code", e.target.value)} />
            <Input label={t("field.symbol")} touch={touch} maxLength={10} value={s.form.symbol} onChange={(e) => s.setForm("symbol", e.target.value)} />
          </div>
          <Choice label={t("field.decimals")} value={s.form.decimals} data-help="currency-decimals" touch={touch} fill onPick={(v) => s.setForm("decimals", v)}
            options={[0, 1, 2, 3, 4].map((n) => ({ id: n, label: String(n) }))} />
          <p className={styles.hint}>{t("field.decimals_hint")}</p>
          {cw?.currency && <p className={styles.hint}>{t("field.locked_hint")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal open={!!xw} onClose={s.close} tone="danger" title={xw ? t("remove_title", { code: xw.currency.code }) : ""} icon={Trash2} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="currency-delete-confirm" onClick={() => void s.saveCurrency()}>
          <Icon icon={Trash2} />{t("remove")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("remove_warning")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal open={!!rw} onClose={s.close} title={t("rate_title", { code: rw?.currency.code ?? "" })} icon={ArrowLeftRight} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="rate-save" onClick={() => void s.saveRate()}>{t("save_rate")}</Button>}>
        {rw && (
          <div className={styles.form}>
            <Choice label={t("rate_way")} value={s.form.direction} data-help="rate-way" touch={touch} fill onPick={(v) => s.setForm("direction", v)}
              options={[{ id: "base_per_unit", label: t("rate_q", { a: rw.currency.code, b: base }) }, { id: "units_per_base", label: t("rate_q", { a: base, b: rw.currency.code }) }]} />
            <Input label={t("rate_value", { b: s.form.direction === "base_per_unit" ? base : rw.currency.code })} touch={touch} inputMode="decimal" dir="ltr"
              value={s.form.rate} onChange={(e) => s.setForm("rate", e.target.value)} />
            <p className={styles.hint}>{t("rate_hint")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      <Modal open={w?.kind === "close"} onClose={s.close} title={t("close.button")} icon={DoorClosed} tone="danger" context={t("title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="close-confirm" onClick={() => void s.closeBusiness()}>
          <Icon icon={DoorClosed} />{t("close.confirm")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.what")}</p>
          <p className={styles.hint}>{t("close.reauth")}</p>
          <Input label={t("close.type", { word: t("close.word") })} touch={touch} value={s.form.confirm} onChange={(e) => s.setForm("confirm", e.target.value)} />
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
    </>
  );
}
