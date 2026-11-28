// apps/customer/app/orders/orders.view.phone.tsx — Orders on a phone (Fresh): every order on its way as a card; a tap
// opens it full screen with its steps, dishes, total and its one action. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { ordersHelp } from "./orders.help.ts";
import { OrderDetail, OrderList, type ViewProps } from "./orders.sections.tsx";

export function OrdersPhone({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="phone" help={ordersHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      detail={<OrderDetail t={t} lang={lang} s={s} />} phoneDetail={s.open && s.item ? { title: s.item.place?.name ?? t("your_order"), onBack: s.close } : null}>
      <OrderList t={t} s={s} large={false} />
    </CustomerShell>
  );
}
