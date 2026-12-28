// apps/customer/app/[slug]/[slug].view.desktop.tsx — a place's page on a large screen (Fresh): the place's band over the menu (its logo,
// name and pin star, what it is), the sections listed on the side, the dishes as cards, and the order as a
// inspector beside them (the Mac layout, customer-shell.tsx) with Place order. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { SeatCard } from "../live-parts.tsx";
import { Cover, MenuList, OrderCard, SectionRail } from "../menu-parts.tsx";
import { placeHelp } from "./[slug].help.ts";
import { SignInButton, SignInWindow, Star, Status, type ViewProps } from "./[slug].sections.tsx";
import menu from "../menu.module.css";
import ui from "../ui.module.css";

export function PlaceDesktop({ t, rtl, lang, s, seat }: ViewProps) {
  const o = s.o, p = o.place;
  const ready = !!p && !p.isClosed && s.supported;
  return (
    <CustomerShell visitor={!o.signedIn} t={t} rtl={rtl} layout="desktop" help={placeHelp} title={p?.name ?? ""} subtitle="" noHeading={ready} buttons={<><SignInButton t={t} s={s} /><Frame t={t} /></>} noInstallBanner
      back={{ label: t("back_places"), onBack: s.back }}
      top={ready ? <Cover t={t} lang={lang} o={o} star={o.signedIn ? <Star t={t} s={s} /> : undefined} /> : undefined}
      detail={ready && o.count ? <OrderCard t={t} lang={lang} o={o} withKind onPlace={() => void s.placeOrder()} /> : undefined}>
      {ready ? <div className={menu.split}><SectionRail t={t} lang={lang} o={o} /><div className={menu.pane}>{seat && <SeatCard t={t} seat={seat} rtl={rtl} />}<MenuList t={t} lang={lang} o={o} /></div></div>
        : <Status t={t} s={s} />}
      <SignInWindow t={t} s={s} />
    </CustomerShell>
  );
}
