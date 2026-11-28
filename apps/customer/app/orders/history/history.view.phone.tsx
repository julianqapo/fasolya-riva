// apps/customer/app/orders/history/history.view.phone.tsx — History on a phone (Fresh): the places as one list; a tap
// opens that place's visits full screen with Order again. Props in, callbacks out.
import { CustomerShell } from "../../customer-shell.tsx";
import { Frame } from "../../frame.tsx";
import { historyHelp } from "./history.help.ts";
import { PlaceList, PlaceVisits, type ViewProps } from "./history.sections.tsx";

export function HistoryPhone({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="phone" help={historyHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      detail={<PlaceVisits t={t} lang={lang} s={s} />} phoneDetail={s.open && s.place ? { title: s.place.place.name, onBack: s.close } : null}>
      <PlaceList t={t} lang={lang} s={s} large={false} />
    </CustomerShell>
  );
}
