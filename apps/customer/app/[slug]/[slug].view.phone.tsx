// apps/customer/app/[slug]/[slug].view.phone.tsx — a place's page on a phone (Fresh): the place's name as the large
// title with its pin star, what it is under it, how you order and where it goes, the section chips, then the menu; the
// floating bar shows the order, which opens full screen with how you order and Place order. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { SeatCard } from "../live-parts.tsx";
import { KindSwitch, MenuList, OrderBar, OrderCard, SectionChips, whereLine } from "../menu-parts.tsx";
import { word } from "../format.ts";
import { placeHelp } from "./[slug].help.ts";
import { Star, Status, type ViewProps } from "./[slug].sections.tsx";
import ui from "../ui.module.css";
import menu from "../menu.module.css";
import styles from "./[slug].module.css";

export function PlacePhone({ t, rtl, lang, s, seat }: ViewProps) {
  const o = s.o, p = o.place, status = <Status t={t} s={s} />;
  const ready = !!p && !p.isClosed && s.supported;
  return (
    <CustomerShell t={t} rtl={rtl} layout="phone" help={placeHelp} title={p?.name ?? ""} buttons={<Frame t={t} />}
      subtitle={p ? [t(`kind_of.${p.type}`), p.city ? word(p.city, lang) : null].filter(Boolean).join(" · ") : ""}
      back={{ label: t("back_places"), onBack: s.back }} titleAfter={ready ? <span className={styles.star}><Star t={t} s={s} /></span> : undefined}
      phoneTools={ready ? <div className={styles.tools}>
        {!p.takesOrders && <p className={menu.closed}>{t("not_taking", { name: p.name })}</p>}
        <KindSwitch t={t} o={o} /><span className={menu.where}>{whereLine({ t, lang, o })}</span>
        <div className={ui.hrow}><SectionChips t={t} lang={lang} o={o} /></div>
      </div> : undefined}
      detail={ready ? <OrderCard t={t} lang={lang} o={o} withKind onPlace={() => void s.placeOrder()} /> : undefined}
      phoneDetail={s.orderOpen ? { title: t("your_order"), onBack: s.closeOrder } : null}
      phoneBar={ready ? <OrderBar t={t} lang={lang} o={o} onOpen={s.openOrder} /> : undefined}>
      {ready ? <>{seat && <SeatCard t={t} seat={seat} rtl={rtl} />}<MenuList t={t} lang={lang} o={o} /></> : status}
    </CustomerShell>
  );
}
