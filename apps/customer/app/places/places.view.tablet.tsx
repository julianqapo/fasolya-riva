// apps/customer/app/places/places.view.tablet.tsx — Places on a tablet (Fresh): the search and the type chips under the
// greeting (the top bar keeps only the tabs and the buttons, so the tabs stay in its centre on every page), every place
// as a card (two across), and "Right now · Your orders" beside them
// only when it has something (an empty pane beside the places wasted a third of the screen).
// Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { placesHelp } from "./places.help.ts";
import { Chips, PlaceList, NowTop, RightNow, Search_, type ViewProps } from "./places.sections.tsx";
import ui from "../ui.module.css";
import styles from "./places.module.css";

export function PlacesTablet({ t, rtl, lang, greeting, s, now }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="tablet" help={placesHelp} title={greeting} subtitle={t("subtitle.large")} buttons={<Frame t={t} />}
      top={<div className={styles.tabletTop}><Search_ t={t} s={s} /><div className={ui.chips}><Chips t={t} s={s} /></div></div>} detail={now.items.length || now.again.length ? <RightNow t={t} rtl={rtl} now={now} /> : undefined}>
      <NowTop t={t} rtl={rtl} now={now} withOrders={false} />
      <PlaceList t={t} lang={lang} s={s} />
    </CustomerShell>
  );
}
