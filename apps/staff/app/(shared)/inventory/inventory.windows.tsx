// apps/staff/app/(shared)/inventory/inventory.windows.tsx — the Inventory page's windows (ADD AND CHANGE IN A WINDOW),
// each made for what it records: stock out of one batch (damaged, expired or used; how many, a note), cancelling a loss,
// and the number at which a product is Low. A batch is returned, corrected or deleted on its invoice, on the supplier's page
// (owner, 2026-12-19: STOCK FROM AN INVOICE RULE, 0371). Props in, callbacks out; no data access.
import { Ban, BellRing, CalendarX2, Flame, PackageMinus, TriangleAlert, Utensils } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import type { LossKind } from "@fasolya/services/inventory";
import { pickText } from "@fasolya/services/text";
import { errorKey } from "./inventory.logic.ts";
import { batchLabel, qty, short, shortDay, type P, type T } from "./inventory.sections.tsx";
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
  const c = useLast(w?.product ?? null);   // the product the window was opened for, never the one picked behind it now
  const moveWin = useLast(w?.kind === "movement" ? w : null);
  const unit = c ? t(`unit.${c.unit}`) : "";
  const where = c ? pickText(c.name, language) : t("title");
  const batch = useLast(s.winBatch);   // as the page shows it now: "left" follows every save and refusal
  return (
    <>
      {/* stock out of one batch */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "loss"} onClose={s.close} title={t("stock_out")} icon={PackageMinus} context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="loss-save" onClick={() => void s.saveLoss()}>
          <Icon icon={PackageMinus} />{t("loss_save")}</Button>}>
        {batch && (
          <div className={styles.form}>
            <div className={`${styles.fact} ${styles.factBatch}`}>
              <div className={styles.factMeta}>
                <b>{batchLabel(t, batch, language)}</b>
                <span className={styles.subCell}>{[shortDay(batch.createdAt, language),
                  batch.expiry && !(batch.isExpired && batch.left > 0) ? t("expires", { date: short(batch.expiry, language) }) : ""].filter(Boolean).join(" · ")}</span>
                {batch.expiry && batch.isExpired && batch.left > 0 && <span className={styles.expired}>{t("expired_on", { date: short(batch.expiry, language) })}</span>}
              </div>
              <div className={styles.factQty}>
                <span className={styles.subCell}>{t("batch_left")}</span>
                <strong className="numeric">{qty(batch.left, language)} {unit}</strong>
              </div>
            </div>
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

      {/* cancel a loss */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "movement"} onClose={s.close} title={moveWin ? t(`kind.${moveWin.movement.type}`) : ""} icon={Ban} tone="danger"
        context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="loss-cancel" onClick={() => void s.cancelMovement()}>
          <Icon icon={Ban} />{t("cancel_loss")}</Button>}>
        {moveWin && (
          <div className={styles.form}>
            <div className={styles.fact}><span>{t("quantity")}</span><strong className="numeric">{qty(moveWin.movement.quantity, language)} {unit}</strong></div>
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

    </>
  );
}
