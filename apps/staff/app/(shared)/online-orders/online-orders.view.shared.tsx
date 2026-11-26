// apps/staff/app/(shared)/online-orders/online-orders.view.shared.tsx — what the three view files share: their props,
// and the open order's panel (its details, with Reject and Approve kept in view under them).
import type { Language } from "@fasolya/ui/i18n";
import { Panel } from "@fasolya/ui/components/Panel";
import type { OnlineOrdersState } from "./online-orders.logic.ts";
import { OrderActions, OrderHead, OrderInfo } from "./online-orders.sections.tsx";
import styles from "./online-orders.module.css";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: OnlineOrdersState };

/** On tablet and desktop the open order sits beside the list; until one is picked, the oldest is shown. */
export function DetailPanel({ t, language, s, touch, size }: Omit<ViewProps, "rtl"> & { touch: boolean; size: number }) {
  const o = s.selectedOrder ?? s.orders[0] ?? null;
  return (
    <Panel page="online-orders" id="detail" t={t} size={size} title={o ? o.customerName : t("detail.none_title")}
      actions={o && <OrderHead t={t} o={o} />}
      footer={o && <OrderActions t={t} language={language} s={s} o={o} touch={touch} />}>
      {o ? <OrderInfo t={t} language={language} s={s} o={o} touch={touch} />
        : <p className={styles.muted}>{s.loading ? "" : t("detail.none")}</p>}
    </Panel>
  );
}

/** The order shown beside the list (the picked one, or the oldest). */
export const currentGroup = (s: OnlineOrdersState) => (s.selectedOrder ?? s.orders[0])?.orderGroup ?? null;
