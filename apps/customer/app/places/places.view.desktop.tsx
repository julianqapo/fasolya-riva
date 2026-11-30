// apps/customer/app/places/places.view.desktop.tsx — Places on a large screen (Fresh): the search in the top bar, the type
// chips under the greeting, every place as a card (two or three across), and "Right now · Your orders" beside them
// only when it has something (an empty pane beside the places wasted a third of the screen).
// Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { placesHelp } from "./places.help.ts";
import { Chips, PlaceList, NowTop, RightNow, Search_, type ViewProps } from "./places.sections.tsx";
import ui from "../ui.module.css";

export function PlacesDesktop({ t, rtl, lang, greeting, s, now }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="desktop" help={placesHelp} title={greeting} subtitle={t("subtitle.large")} buttons={<Frame t={t} />}
      tools={<Search_ t={t} s={s} />} top={<div className={ui.chips}><Chips t={t} s={s} /></div>} detail={now.items.length || now.again.length ? <RightNow t={t} rtl={rtl} now={now} /> : undefined}>
      <NowTop t={t} rtl={rtl} now={now} withOrders={false} />
      <PlaceList t={t} lang={lang} s={s} />
    </CustomerShell>
  );
}
