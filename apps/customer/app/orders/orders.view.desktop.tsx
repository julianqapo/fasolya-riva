// apps/customer/app/orders/orders.view.desktop.tsx — Orders on a large screen (Fresh): the orders on their way as cards, the chosen
// one beside them (the inspector on a large screen) with its steps, dishes, total and its one action. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { ordersHelp } from "./orders.help.ts";
import { OrderDetail, OrderList, type ViewProps } from "./orders.sections.tsx";

export function OrdersDesktop({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="desktop" help={ordersHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      detail={s.item ? <OrderDetail t={t} lang={lang} s={s} /> : undefined}>
      <OrderList t={t} s={s} large />
    </CustomerShell>
  );
}
