// apps/customer/app/places/places.view.phone.tsx — Places on a phone (Fresh): the greeting as the large title, the
// search and the type chips under it, then every place as a plain row, pinned first. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { placesHelp } from "./places.help.ts";
import { Chips, PlaceList, NowTop, Search_, type ViewProps } from "./places.sections.tsx";
import ui from "../ui.module.css";
import styles from "./places.module.css";

export function PlacesPhone({ t, rtl, lang, greeting, s, now }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="phone" help={placesHelp} title={greeting} subtitle={t("subtitle")} buttons={<Frame t={t} />}
      phoneTools={<div className={styles.tools}><Search_ t={t} s={s} /><div className={ui.hrow}><Chips t={t} s={s} /></div></div>}>
      <NowTop t={t} rtl={rtl} now={now} withOrders={true} />
      <PlaceList t={t} lang={lang} s={s} />
    </CustomerShell>
  );
}
