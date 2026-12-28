// apps/customer/app/orders/history/history.view.tablet.tsx — History on a tablet: the chips, then every closed bill as one list,
// newest first, the chosen bill beside it as a floating card with QR code and Order again. Props in, callbacks out.
import { CustomerShell } from "../../customer-shell.tsx";
import { Frame } from "../../frame.tsx";
import { historyHelp } from "./history.help.ts";
import { HistoryChips, HistoryWindows, VisitDetail, VisitList, type ViewProps } from "./history.sections.tsx";

export function HistoryTablet({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="tablet" help={historyHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      top={<HistoryChips t={t} lang={lang} s={s} />}
      detail={s.visit ? <VisitDetail t={t} lang={lang} s={s} /> : undefined}>
      <VisitList t={t} lang={lang} s={s} large />
      <HistoryWindows t={t} lang={lang} s={s} />
    </CustomerShell>
  );
}
