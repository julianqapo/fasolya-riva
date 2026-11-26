// apps/staff/app/(shared)/online-orders/online-orders.view.phone.tsx — Online orders on a phone: the list of waiting
// orders; tapping one opens it as a sheet from the bottom, with Reject and Approve under the thumb. Props in,
// callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Modal } from "@fasolya/ui/components/Modal";
import { staffNav } from "../../../business-types/nav.ts";
import { onlineOrdersHelp } from "./online-orders.help.ts";
import { OrderActions, OrderInfo, OrderList, RejectModal, typeIcon } from "./online-orders.sections.tsx";
import type { ViewProps } from "./online-orders.view.shared.tsx";

export function OnlineOrdersPhone({ t, language, rtl, s }: ViewProps) {
  const o = s.selectedOrder;
  return (
    <AppShell businessName="Riva Restaurant" nav={staffNav(t, "/online-orders/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={onlineOrdersHelp} t={t} rtl={rtl} />}>
      <OrderList t={t} language={language} s={s} touch current={s.selected} />
      <Modal open={o !== null} onClose={() => s.pick(null)} title={o?.customerName ?? ""} icon={typeIcon(o?.orderType ?? "takeaway")}
        context={o ? t("sheet.context", { type: t(`type.${o.orderType}`) }) : ""} closeLabel={t("close")}
        footer={o && <OrderActions t={t} language={language} s={s} o={o} touch />}>
        {o && <OrderInfo t={t} language={language} s={s} o={o} touch withHead />}
      </Modal>
      <RejectModal t={t} s={s} touch />
    </AppShell>
  );
}
