// apps/customer/app/orders/history/history.view.tablet.tsx — History on a tablet (Fresh): the places as one list, the chosen
// place's visits beside it as a floating card with Order again. Props in, callbacks out.
import { CustomerShell } from "../../customer-shell.tsx";
import { Frame } from "../../frame.tsx";
import { historyHelp } from "./history.help.ts";
import { PlaceList, PlaceVisits, type ViewProps } from "./history.sections.tsx";

export function HistoryTablet({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="tablet" help={historyHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      detail={s.place ? <PlaceVisits t={t} lang={lang} s={s} /> : undefined}>
      <PlaceList t={t} lang={lang} s={s} large />
    </CustomerShell>
  );
}
