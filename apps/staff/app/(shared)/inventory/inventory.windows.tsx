// apps/staff/app/(shared)/inventory/inventory.windows.tsx — the Inventory page's windows (ADD AND CHANGE IN A WINDOW),
// each made for what it records: stock out of one batch (damaged, expired or used; how many, a note), correcting a batch
// made here (the right quantity and its cost on the number pad), deleting an unused one, cancelling a loss, a batch made
// in-house (how many, expiry, its cost on the pad), and the number at which a product is Low. A bought batch is returned,
// corrected or deleted on its invoice, on the supplier's page (owner, 2026-12-19). Props in, callbacks out; no data access.
import { Ban, BellRing, CalendarX2, ChefHat, Flame, PackageMinus, Pencil, Trash2, TriangleAlert, Utensils } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import type { LossKind } from "@fasolya/services/inventory";
import { pickText } from "@fasolya/services/text";
import { errorKey } from "./inventory.logic.ts";
import { qty, type P, type T } from "./inventory.sections.tsx";
import styles from "./inventory.module.css";

function Problem({ t, code }: { t: T; code: string | null }) {
  return (
    <Reveal show={!!code} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p>
    </Reveal>
  );
}

// no Returned: what goes back to the supplier is returned on its invoice, where it was bought (owner, 2026-12-19)
const KINDS: { id: LossKind; icon: typeof Flame }[] = [
  { id: "damaged", icon: Flame }, { id: "write_off", icon: CalendarX2 }, { id: "consumed", icon: Utensils }];

export function InventoryWindows({ t, language, s, touch }: P) {
  const w = s.win;
  const c = w?.product ?? null;   // the product the window was opened for, never the one picked behind it now
  const unit = c ? t(`unit.${c.unit}`) : "";
  const where = c ? pickText(c.name, language) : t("title");
  const batch = s.winBatch;   // as the page shows it now: "left" follows every save and refusal
  return (
    <>
      {/* stock out of one batch */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "loss"} onClose={s.close} title={t("stock_out")} icon={PackageMinus} context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="loss-save" onClick={() => void s.saveLoss()}>
          <Icon icon={PackageMinus} />{t("loss_save")}</Button>}>
        {batch && (
          <div className={styles.form}>
            <div className={styles.fact}><span>{t("batch_left")}</span><strong className="numeric">{qty(batch.left, language)} {unit}</strong></div>
            <Choice label={t("why")} value={s.form.kind} data-help="loss-kind" touch={touch} onPick={(v) => s.setForm("kind", v)}
              options={KINDS.map((k) => ({ id: k.id, label: t(`kind.${k.id}`), icon: k.icon }))} />
            <p className={styles.hint}>{t(`kind_hint.${s.form.kind}`)}</p>
            <div className={styles.pair}>
              <Input label={t("how_many", { unit })} touch={touch} inputMode="decimal" dir="ltr" value={s.form.quantity} onChange={(e) => s.setForm("quantity", e.target.value)} />
              <Input label={t("note")} touch={touch} maxLength={200} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
            </div>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* correct a batch made here (a bought one is corrected on its invoice): the right quantity and what it cost to make */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "correct"} onClose={s.close} title={t("correct_title")} icon={Pencil} context={where} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveCorrect()}>
          {t("save")}</Button>}>
        {batch && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <Input label={t("right_quantity", { unit })} touch={touch} inputMode="decimal" dir="ltr" value={s.form.quantity}
                onChange={(e) => s.setForm("quantity", e.target.value)} />
              <Input label={t("why_optional")} touch={touch} maxLength={200} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
              <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("correct_warning")}</p>
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.form.total} onChange={(v) => s.setForm("total", v)} label={t("produce_cost")} currency={batch.currency.code}
              eraseLabel={t("erase")} touch={touch} />
          </div></div>
        )}
      </Modal>

      {/* delete an unused batch */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "remove"} onClose={s.close} title={t("delete_title")} icon={Trash2} tone="danger" context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="remove-confirm" onClick={() => void s.removeBatch()}>
          <Icon icon={Trash2} />{t("delete")}</Button>}>
        {batch && <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("delete_warning", { n: qty(batch.quantity, language), unit })}</p>
          <Problem t={t} code={s.problem} /></div>}
      </Modal>

      {/* cancel a loss */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "movement"} onClose={s.close} title={w?.kind === "movement" ? t(`kind.${w.movement.type}`) : ""} icon={Ban} tone="danger"
        context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="loss-cancel" onClick={() => void s.cancelMovement()}>
          <Icon icon={Ban} />{t("cancel_loss")}</Button>}>
        {w?.kind === "movement" && (
          <div className={styles.form}>
            <div className={styles.fact}><span>{t("quantity")}</span><strong className="numeric">{qty(w.movement.quantity, language)} {unit}</strong></div>
            <Input label={t("why_optional")} touch={touch} maxLength={200} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
            <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("cancel_warning")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* the number at which the product is Low (LOW STOCK RULE) */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "limit"} onClose={s.close} title={t("low_limit_title")} icon={BellRing} context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="low-limit-save" onClick={() => void s.saveLimit()}>
          {t("save")}</Button>}>
        <div className={styles.form}>
          {c && <div className={styles.fact}><span>{t("col.left")}</span><strong className="numeric">{qty(c.left, language)} {unit}</strong></div>}
          <Input label={t("low_limit_field", { unit })} touch={touch} inputMode="decimal" dir="ltr" value={s.form.quantity} onChange={(e) => s.setForm("quantity", e.target.value)} />
          <p className={styles.hint}>{t("low_limit_hint")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      {/* a batch made in-house */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "produce"} onClose={s.close} title={t("produce")} icon={ChefHat} context={where} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="produce-save" onClick={() => void s.saveProduce()}>
          <Icon icon={ChefHat} />{t("produce_save")}</Button>}>
        {s.base && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <p className={styles.hint}>{t("produce_hint")}</p>
              <Input label={t("how_many", { unit })} touch={touch} inputMode="decimal" dir="ltr" value={s.form.quantity} onChange={(e) => s.setForm("quantity", e.target.value)} />
              <Input label={t("expiry")} touch={touch} type="date" dir="ltr" value={s.form.expiry} onChange={(e) => s.setForm("expiry", e.target.value)} />
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.form.total} onChange={(v) => s.setForm("total", v)} label={t("produce_cost")} currency={s.base.code}
              eraseLabel={t("erase")} touch={touch} />
          </div></div>
        )}
      </Modal>
    </>
  );
}
