// apps/customer/app/[slug]/(restaurant)/table/table.view.phone.tsx — the table page on a phone (Fresh): the place's name
// as the large title, "At <place> · since <time>" under it, the four tabs, then the tab: Menu (your orders waiting or refused, section chips, dishes, the
// floating bar that opens the order full screen), Bill (waiting orders, the bill with Ask for the bill, Leave table),
// Gifts (your gift card, the wishes here), Chat (the people here; an open chat full screen with Back). Props in, callbacks out.
import { CustomerShell } from "../../../customer-shell.tsx";
import { Frame } from "../../../frame.tsx";
import { MenuList, NotTaking, OrderBar, OrderCard, SectionChips } from "../../../menu-parts.tsx";
import { tableHelp } from "./table.help.ts";
import { BillLines, ChatPane, GiftCard, LeaveRow, NotHere, head, People, TableWindows, Tabs, Waiting, Wishes, type ViewProps } from "./table.sections.tsx";
import ui from "../../../ui.module.css";

export function TablePhone({ t, rtl, lang, s }: ViewProps) {
  const p = s.o.place, P = { t, lang, s };
  const { title, subtitle, back } = head({ t, lang, s });
  if (!s.here)
    return <CustomerShell t={t} rtl={rtl} layout="phone" help={tableHelp} title={title} subtitle={subtitle} buttons={<Frame t={t} />} back={back}><NotHere t={t} s={s} /></CustomerShell>;
  const inChat = s.tab === "chat" && s.chat?.status === "accepted";
  const detail = s.tab === "menu" ? <OrderCard t={t} lang={lang} o={s.o} onPlace={() => void s.placeOrder()} /> : inChat ? <ChatPane {...P} /> : undefined;
  const phoneDetail = s.tab === "menu" && s.orderOpen ? { title: t("your_order"), onBack: s.closeOrder }
    : inChat ? { title: s.chat!.nickname, onBack: s.closeChat } : null;
  return (
    <CustomerShell t={t} rtl={rtl} layout="phone" help={tableHelp} title={title} subtitle={subtitle} buttons={<Frame t={t} />} back={back}
      contentKey={s.tab} detail={detail} phoneDetail={phoneDetail}
      phoneTools={<><Tabs t={t} s={s} />{s.tab === "menu" && <NotTaking t={t} o={s.o} />}{s.tab === "menu" && <div className={ui.hrow}><SectionChips t={t} lang={lang} o={s.o} /></div>}</>}
      phoneBar={s.tab === "menu" ? <OrderBar t={t} lang={lang} o={s.o} onOpen={s.openOrder} /> : undefined}>
      {s.tab === "menu" && <><Waiting {...P} /><MenuList t={t} lang={lang} o={s.o} /></>}
      {s.tab === "bill" && <><Waiting {...P} /><BillLines {...P} withRows /><LeaveRow t={t} s={s} /></>}
      {s.tab === "gifts" && <><h2 className={ui.area}>{t("gifts_at", { name: s.o.place?.name ?? "" })}</h2><GiftCard {...P} /><Wishes {...P} /></>}
      {s.tab === "chat" && <People t={t} s={s} large={false} />}
      <TableWindows {...P} />
    </CustomerShell>
  );
}
