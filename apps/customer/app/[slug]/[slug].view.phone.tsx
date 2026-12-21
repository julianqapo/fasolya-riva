// apps/customer/app/[slug]/[slug].view.phone.tsx — a place's page on a phone (Fresh): the place's name as the large
// title with its pin star, what it is under it, the section chips, then the menu; the
// floating bar shows the order. A visitor (not signed in) gets Fasolya's bar, the place's band and the chips over the menu
// (customer-shell.tsx: VisitorShell; owner, 2026-12-20). The floating bar shows only once a dish is in it and opens full screen with how you order and Place order. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { SeatCard } from "../live-parts.tsx";
import { Cover, MenuList, NotTaking, OrderBar, OrderCard, ChipRow } from "../menu-parts.tsx";
import { word } from "../format.ts";
import { placeHelp } from "./[slug].help.ts";
import { SignInButton, SignInWindow, Star, Status, type ViewProps } from "./[slug].sections.tsx";
import ui from "../ui.module.css";
import menu from "../menu.module.css";
import styles from "./[slug].module.css";

export function PlacePhone({ t, rtl, lang, s, seat }: ViewProps) {
  const o = s.o, p = o.place, status = <Status t={t} s={s} />;
  const ready = !!p && !p.isClosed && s.supported;
  return (
    <CustomerShell visitor={!o.signedIn} t={t} rtl={rtl} layout="phone" help={placeHelp} title={p?.name ?? ""} buttons={<><SignInButton t={t} s={s} /><Frame t={t} /></>} noInstallBanner
      subtitle={p ? [t(`kind_of.${p.type}`), p.city ? word(p.city, lang) : null].filter(Boolean).join(" · ") : ""}
      back={{ label: t("back_places"), onBack: s.back }} titleAfter={ready ? <span className={styles.star}><Star t={t} s={s} /></span> : undefined}
      top={ready ? <div className={styles.tools}><Cover t={t} lang={lang} o={o} /><ChipRow t={t} lang={lang} o={o} /></div> : undefined}
      phoneTools={ready ? <div className={styles.tools}>
        <NotTaking t={t} o={o} />
        <ChipRow t={t} lang={lang} o={o} />
      </div> : undefined}
      detail={ready ? <OrderCard t={t} lang={lang} o={o} withKind onPlace={() => void s.placeOrder()} /> : undefined}
      phoneDetail={s.orderOpen ? { title: t("your_order"), onBack: s.closeOrder } : null}
      phoneBar={ready ? <OrderBar t={t} lang={lang} o={o} onOpen={s.openOrder} /> : undefined}>
      {ready ? <>{seat && <SeatCard t={t} seat={seat} rtl={rtl} />}<MenuList t={t} lang={lang} o={o} /></> : status}
      <SignInWindow t={t} s={s} />
    </CustomerShell>
  );
}
