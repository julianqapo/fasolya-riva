// apps/customer/app/orders/history/history.view.desktop.tsx — History on a large screen (Fresh): the places as one list, the chosen
// place's visits beside it (the inspector on a large screen) with Order again. Props in, callbacks out.
import { CustomerShell } from "../../customer-shell.tsx";
import { Frame } from "../../frame.tsx";
import { historyHelp } from "./history.help.ts";
import { PlaceList, PlaceVisits, type ViewProps } from "./history.sections.tsx";

export function HistoryDesktop({ t, rtl, lang, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="desktop" help={historyHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      detail={s.place ? <PlaceVisits t={t} lang={lang} s={s} /> : undefined}>
      <PlaceList t={t} lang={lang} s={s} large />
    </CustomerShell>
  );
}
