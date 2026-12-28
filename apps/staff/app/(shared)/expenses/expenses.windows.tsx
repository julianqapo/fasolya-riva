// apps/staff/app/(shared)/expenses/expenses.windows.tsx — the Expenses page's windows (ADD AND CHANGE IN A WINDOW), each
// made for what it records: an expense (its kind, who got it, paid by, the number pad), the kinds of expense (add,
// rename, remove), cash in or out of the drawer or tips handed out (the pad), and cancelling an expense or a cash move.
// No window has a "?" of its own: the page's help is questions whose steps walk through them, in a panel that stays open
// above them (CLAUDE.md section 7, HELP IS QUESTIONS). Props in, callbacks out; no data access.
import { ArrowDownToLine, ArrowUpFromLine, Ban, Banknote, CreditCard, HandCoins, Landmark, Plus, Receipt, Save, Settings2, Trash2,
  TriangleAlert, Wallet } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { errorKey } from "./expenses.logic.ts";
import { money, type P, type T } from "./expenses.sections.tsx";
import styles from "./expenses.module.css";

const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

function Problem({ t, code }: { t: T; code: string | null }) {
  return (
    <Reveal show={!!code} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p>
    </Reveal>
  );
}

/** `compact`: the phone, where labels the pills already say are kept for screen readers only, so every sheet fits. */
export function ExpensesWindows({ t, language, s, touch, compact = false }: P & { compact?: boolean }) {
  const w = s.win;
  const cancelWin = useLast(w?.kind === "cancel_expense" || w?.kind === "cancel_cash" ? w : null);
  const d = s.data;
  const c = s.currency;
  const pad = c && d && <AmountPad value={s.form.amount} onChange={(v) => s.setForm("amount", v)} label={t("amount")} currency={c.code}
    eraseLabel={t("erase")} touch={touch} currencies={d.currencies} currencyId={s.form.idCurrency} onCurrency={(id) => s.setForm("idCurrency", id)}
    currencyLabel={t("currency")} />;
  const drawerNow = d?.drawer.find((x) => x.currency.id === s.form.idCurrency);
  return (
    <>
      {/* an expense */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "expense"} onClose={s.close} title={t("add_expense")} icon={Receipt} context={t("title")} closeLabel={t("close")}
        origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="expense-save" onClick={() => void s.saveExpense()}>
          <Icon icon={Save} />{t("save_expense")}</Button>}>
        {d && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              {d.types.length > 0
                ? <Select label={t("kind")} touch={touch} value={s.form.idType ? String(s.form.idType) : ""} placeholder={t("choose")}
                    options={d.types.map((x) => ({ value: String(x.id), label: x.name }))} onChange={(e) => s.setForm("idType", Number(e.target.value))} />
                : <div className={`${styles.fact} ${styles.factAction}`}><span>{t("no_kinds")}</span>
                    <Button touch={touch} data-help="expense-kind-add" onClick={s.kindsFromExpense}><Icon icon={Plus} />{t("add_kind")}</Button></div>}
              <div className={styles.pair}>
                <Input label={t("paid_to")} touch={touch} maxLength={200} value={s.form.recipient} onChange={(e) => s.setForm("recipient", e.target.value)} />
                <Input label={t("note")} touch={touch} maxLength={200} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
              </div>
              <Choice label={t("paid_by")} value={s.form.method} data-help="expense-method" touch={touch} fill hideLabel={compact} onPick={(v) => s.setForm("method", v)}
                options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} />
              <Problem t={t} code={s.problem} />
            </div>
            {pad}
          </div></div>
        )}
      </Modal>

      {/* the kinds of expense */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "types"} onClose={s.close} title={t("kinds")} icon={Settings2} context={t(w?.kind === "types" && w.back ? "add_expense" : "title")}
        closeLabel={t("close")} origin={s.origin} back={w?.kind === "types" && w.back ? { label: t("add_expense"), onBack: s.backToExpense } : undefined}>
        {d && (
          <div className={styles.form}>
            <div className={styles.addRow}>
              <Input label={t("new_kind")} touch={touch} maxLength={200} value={s.newType} onChange={(e) => s.setNewType(e.target.value)} />
              <Button variant="primary" touch={touch} data-help="kind-add" disabled={s.busy} onClick={() => s.addType()}><Icon icon={Plus} />{t("add")}</Button>
            </div>
            <div className={styles.types}>
              {d.types.map((x) => {
                const changed = (s.typeNames[x.id] ?? x.name) !== x.name;
                return (
                  <div key={x.id} className={styles.typeRow}>
                    <Input label={t("name")} touch={touch} maxLength={200} value={s.typeNames[x.id] ?? x.name} onChange={(e) => s.setTypeName(x.id, e.target.value)} />
                    <Button touch={touch} data-help="obvious" disabled={!changed || s.busy} aria-label={t("save")} title={t("save")}
                      onClick={() => s.saveType(x, false)}><Icon icon={Save} /></Button>
                    <Button touch={touch} variant="quietDanger" data-help="kind-remove" disabled={s.busy} aria-label={t("remove")} title={t("remove")}
                      onClick={() => s.saveType(x, true)}><Icon icon={Trash2} /></Button>
                  </div>
                );
              })}
            </div>
            <p className={styles.hint}>{t("kinds_hint")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* cash in or out of the drawer */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "cash"} onClose={s.close} title={t("cash_in_out")} icon={Wallet} context={t("drawer")} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveCash()}>
          <Icon icon={Save} />{t(`save_${s.form.way}`)}</Button>}>
        {d && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <Choice label={t("what")} value={s.form.way} data-help="cash-way" touch={touch} fill hideLabel={compact} onPick={(v) => s.setForm("way", v)}
                options={[{ id: "in", label: t("way.in"), icon: ArrowDownToLine }, { id: "out", label: t("way.out"), icon: ArrowUpFromLine },
                  { id: "tips", label: t("way.tips"), icon: HandCoins }]} />
              <Reveal show={s.form.way === "tips"} gap={12}>
                <Choice label={t("paid_by")} value={s.form.method} data-help="cash-method" touch={touch} fill hideLabel={compact} onPick={(v) => s.setForm("method", v)}
                  options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} />
              </Reveal>
              {!compact && <p className={styles.hint}>{t(`way_hint.${s.form.way}`)}</p>}
              {drawerNow && <div className={styles.fact}><span>{t(s.form.way === "tips" ? "tips_now" : "drawer_now")}</span>
                <strong className="numeric">{money(s.form.way === "tips" ? drawerNow.tips : drawerNow.balance, drawerNow.currency, language)}</strong></div>}
              <Input label={t("note")} touch={touch} maxLength={200} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
              <Problem t={t} code={s.problem} />
            </div>
            {pad}
          </div></div>
        )}
      </Modal>

      {/* cancel an expense or a cash move */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "cancel_expense" || w?.kind === "cancel_cash"} onClose={s.close} tone="danger" icon={Ban} closeLabel={t("close")} origin={s.origin}
        title={cancelWin?.kind === "cancel_expense" ? cancelWin.expense.kind : cancelWin?.kind === "cancel_cash" ? t(cancelWin.move.isTipPayout ? "way.tips" : cancelWin.move.amount > 0 ? "way.in" : "way.out") : ""}
        context={t(cancelWin?.kind === "cancel_cash" ? "drawer" : "title")}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="cancel-confirm" onClick={() => void s.cancel()}>
          <Icon icon={Ban} />{t("cancel_it")}</Button>}>
        {cancelWin && (
          <div className={styles.form}>
            <div className={styles.fact}><span>{t("amount")}</span><strong className="numeric">
              {cancelWin.kind === "cancel_expense" ? money(cancelWin.expense.amount, cancelWin.expense.currency, language) : money(Math.abs(cancelWin.move.amount), cancelWin.move.currency, language)}</strong></div>
            <Input label={t("why_optional")} touch={touch} maxLength={200} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
            <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t(cancelWin.kind === "cancel_cash" && cancelWin.move.method !== "cash" ? "cancel_warning_tips_non_cash" : "cancel_warning")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>
    </>
  );
}
