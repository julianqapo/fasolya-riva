// apps/staff/app/(shared)/settings/settings.sections.tsx — the Settings page's parts and windows, the same in every
// layout: the currencies (each with its rate and Edit, Rate), and closing the business (set apart, in red). Props in,
// callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeftRight, Coins, DoorClosed, Pencil, Plus, Star, Trash2, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import { errorKey, type SettingsState } from "./settings.logic.ts";
import styles from "./settings.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SettingsState; touch: boolean };

/** "1 USD = 1,310 IQD": the rate the way it is read, the stronger currency on the left. */
function rateLine(t: T, language: Language, code: string, baseCode: string, rate: number) {
  return rate >= 1 ? t("rate_line", { a: code, n: formatNumber(rate, language, rate % 1 ? 2 : 0), b: baseCode })
    : t("rate_line", { a: baseCode, n: formatNumber(1 / rate, language, 2), b: code });
}

export function Currencies({ t, language, s, touch }: P) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
  if (s.loading) return <div className={styles.list}>{[0, 1].map((i) => <Skeleton key={i} height={96} radius={20} />)}</div>;
  return (
    <div className={styles.list}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.list!.map((c, i) => (
          <ListRow key={c.id} index={i}>
            <article className={`${styles.card} ${c.isActive ? "" : styles.off}`}>
              <span className={styles.code}>{c.code}</span>
              <span className={styles.text}>
                <span className={styles.name}>{c.symbol} · {t("decimals", { n: formatNumber(c.decimals, language) })}{c.isActive ? "" : ` · ${t("not_offered")}`}</span>
                <span className={styles.meta}>{c.isBase ? <><Icon icon={Star} size={14} />{t("base")}</>
                  : c.rate && s.base ? rateLine(t, language, c.code, s.base.code, c.rate) : <><Icon icon={TriangleAlert} size={14} />{t("no_rate")}</>}</span>
              </span>
              <span className={styles.buttons}>
                {!c.isBase && <Button touch={touch} data-help="currency-rate" onClick={(e) => s.open({ kind: "rate", currency: c }, e.currentTarget.getBoundingClientRect())}>
                  <Icon icon={ArrowLeftRight} />{t("rate")}</Button>}
                <Button touch={touch} data-help="currency-edit" aria-label={t("edit")} title={t("edit")}
                  onClick={(e) => s.open({ kind: "currency", currency: c }, e.currentTarget.getBoundingClientRect())}><Icon icon={Pencil} /></Button>
              </span>
            </article>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

export function AddCurrency({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button variant="primary" touch={touch} className={styles.grow} data-help="currency-add" disabled={!s.list}
    onClick={(e) => s.open({ kind: "currency", currency: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("add_currency")}</Button>;
}

/** Closing the business: set apart, in red, with what it means. */
export function DangerZone({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.list}>
      <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.what")}</p>
      <p className={styles.hint}>{t("close.keep")}</p>
      <Button variant="danger" touch={touch} data-help="close-business" onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}>
        <Icon icon={DoorClosed} />{t("close.button")}</Button>
    </div>
  );
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p></Reveal>;
}

export function SettingsWindows({ t, s, touch }: P) {
  const w = s.win;
  const cw = w?.kind === "currency" ? w : null;
  const rw = w?.kind === "rate" ? w : null;
  const base = s.base?.code ?? "";
  return (
    <>
      <Modal open={!!cw} onClose={s.close} title={t(cw?.currency ? "edit_currency" : "add_currency")} icon={Coins} context={t("title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<div className={styles.actions}>
          {cw?.currency && !cw.currency.isBase && <Button variant="quietDanger" touch={touch} data-help="currency-delete" disabled={s.busy}
            onClick={() => void s.saveCurrency(true)}><Icon icon={Trash2} />{t("delete")}</Button>}
          <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="currency-save" onClick={() => void s.saveCurrency()}>
            {t(cw?.currency ? "save" : "add_currency")}</Button>
        </div>}>
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("field.code")} touch={touch} dir="ltr" maxLength={3} autoCapitalize="characters" value={s.form.code} onChange={(e) => s.setForm("code", e.target.value)} />
            <Input label={t("field.symbol")} touch={touch} maxLength={10} value={s.form.symbol} onChange={(e) => s.setForm("symbol", e.target.value)} />
          </div>
          <Choice label={t("field.decimals")} value={s.form.decimals} data-help="currency-decimals" touch={touch} fill onPick={(v) => s.setForm("decimals", v)}
            options={[0, 1, 2, 3, 4].map((n) => ({ id: n, label: String(n) }))} />
          <p className={styles.hint}>{t("field.decimals_hint")}</p>
          {cw?.currency && !cw.currency.isBase && <Switch on={s.form.isActive} label={t("field.offered")} touch={touch} data-help="currency-offered"
            onChange={(on) => s.setForm("isActive", on)} />}
          {cw?.currency && <p className={styles.hint}>{t("field.locked_hint")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal open={!!rw} onClose={s.close} title={t("rate_title", { code: rw?.currency.code ?? "" })} icon={ArrowLeftRight} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="rate-save" onClick={() => void s.saveRate()}>{t("save")}</Button>}>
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
        footer={<Button variant="danger" touch={touch} className={styles.grow} loading={s.busy} data-help="close-confirm" onClick={() => void s.closeBusiness()}>
          <Icon icon={DoorClosed} />{t("close.confirm")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.warning")}</p>
          <p className={styles.hint}>{t("close.reauth")}</p>
          <Input label={t("close.type", { word: t("close.word") })} touch={touch} value={s.form.confirm} onChange={(e) => s.setForm("confirm", e.target.value)} />
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
    </>
  );
}
