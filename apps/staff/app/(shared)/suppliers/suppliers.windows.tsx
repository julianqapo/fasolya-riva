// apps/staff/app/(shared)/suppliers/suppliers.windows.tsx — the supplier window (ADD AND CHANGE IN A WINDOW): its name and
// email, and on Edit whether it is active and Remove. The Suppliers page opens it to add one; a supplier's own page
// (supplier/) opens the same window to change or remove them, so one supplier window looks the same everywhere (STRICT
// SCREEN RULES 28). Props in, callbacks out.
import { Pencil, Trash2, TriangleAlert, Truck } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Switch } from "@fasolya/ui/components/Switch";
import styles from "./suppliers.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type Form = { name: string; email: string; isActive: boolean };
/** What the window needs from its page's logic. `supplier`: the one being changed, null to add one. `owedText`: what is
 *  open with them, when this login sees money and the total points the way of the refusal; a Remove refused for money owed
 *  then says how much (REMOVED SUPPLIER RULE), else the same words without it, never a blank. */
export type SupplierWin = { open: boolean; supplier: { name: string } | null; origin: DOMRect | null; close: () => void; busy: boolean;
  problem: string | null; frozen: boolean; form: Form; setForm: <K extends keyof Form>(k: K, v: Form[K]) => void; save: (removed?: boolean) => void;
  owedText: string | undefined; errorKey: (code: string) => string };

/** The refusal's words (with the amount owed, when known). */
export function Problem({ t, code, amount, errorKey }: { t: T; code: string | null; amount?: string; errorKey: (code: string) => string }) {
  const withAmount = !!amount && (code === "SUPPLIER_OWED" || code === "SUPPLIER_OWES_US");
  return (
    <Reveal show={!!code} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? (withAmount ? t(`error.${code}_amount`, { amount }) : t(errorKey(code))) : ""}</p>
    </Reveal>
  );
}

export function SupplierWindow({ t, w, touch, context }: { t: T; w: SupplierWin; touch: boolean; context: string }) {
  const edit = !!w.supplier;
  return (
    <Modal frozen={w.frozen} help={null} open={w.open} onClose={w.close} title={t(edit ? "edit_supplier" : "add_supplier")} icon={edit ? Pencil : Truck}
      context={context} closeLabel={t("close")} origin={w.origin}
      footer={<div className={styles.actions}>
        {edit && <Button variant="quietDanger" touch={touch} data-help="supplier-remove" disabled={w.busy} onClick={() => w.save(true)}>
          <Icon icon={Trash2} />{t("remove")}</Button>}
        <Button variant="primary" touch={touch} loading={w.busy} data-help="obvious" onClick={() => w.save()}>{t(edit ? "save" : "add_supplier")}</Button>
      </div>}>
      <div className={styles.form}>
        <Input label={t("field.name")} touch={touch} maxLength={200} value={w.form.name} onChange={(e) => w.setForm("name", e.target.value)} />
        <Input label={t("field.email")} touch={touch} type="email" dir="ltr" maxLength={320} value={w.form.email}
          onChange={(e) => w.setForm("email", e.target.value)} />
        {edit && <Switch on={w.form.isActive} label={t("field.active")} touch={touch} data-help="supplier-active" onChange={(on) => w.setForm("isActive", on)} />}
        {edit && <p className={styles.hint}>{t("field.active_hint")}</p>}
        <Problem t={t} code={w.problem} amount={w.owedText} errorKey={w.errorKey} />
      </div>
    </Modal>
  );
}
