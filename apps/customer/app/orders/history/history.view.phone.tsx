// apps/customer/app/orders/history/history.view.phone.tsx — History on a phone: the chips, then every closed bill as one list,
// newest first; a tap opens the bill full screen with QR code and Order again. The windows go with whichever part is drawn:
// an open bill replaces the list on the phone, and the QR window must still open from it. Props in, callbacks out.
import { CustomerShell } from "../../customer-shell.tsx";
import { Frame } from "../../frame.tsx";
import { historyHelp } from "./history.help.ts";
import { HistoryChips, HistoryWindows, VisitDetail, VisitList, type ViewProps } from "./history.sections.tsx";

export function HistoryPhone({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="phone" help={historyHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      phoneTools={<HistoryChips t={t} lang={lang} s={s} />}
      detail={<><VisitDetail t={t} lang={lang} s={s} /><HistoryWindows t={t} lang={lang} s={s} /></>} phoneDetail={s.open && s.visit ? { title: s.visit.place.name, onBack: s.close } : null}>
      <VisitList t={t} lang={lang} s={s} large={false} />
      <HistoryWindows t={t} lang={lang} s={s} />
    </CustomerShell>
  );
}
