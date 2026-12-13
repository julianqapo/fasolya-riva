// apps/customer/app/[slug]/(restaurant)/table/table.large.tsx — the table page on a tablet and a large screen (Fresh),
// shared by both views: the tabs under the heading; Menu = your orders waiting or refused, the sections on the side and the dishes, the order as the
// card beside them; Bill = the waiting orders and the bill, beside them Ask for the bill and Leave table; Gifts = the
// wishes here, beside them your own gift card; Chat = the people here, beside them the open chat. Props in, callbacks out.
import { CustomerShell } from "../../../customer-shell.tsx";
import { Frame } from "../../../frame.tsx";
import { MenuList, NotTaking, OrderCard, SectionRail } from "../../../menu-parts.tsx";
import { tableHelp } from "./table.help.ts";
import { AskRow, PayRow, BillLines, ChatPane, GiftCard, LeaveRow, NotHere, head, People, SideHead, TableWindows, Tabs, Waiting, Wishes, type ViewProps } from "./table.sections.tsx";
import menu from "../../../menu.module.css";
import ui from "../../../ui.module.css";
import styles from "./table.module.css";

export function TableLarge({ t, rtl, lang, s, layout }: ViewProps & { layout: "tablet" | "desktop" }) {
  const p = s.o.place, P = { t, lang, s };
  const { title, subtitle, back } = head({ t, lang, s });
  if (!s.here)
    return <CustomerShell t={t} rtl={rtl} layout={layout} help={tableHelp} title={title} subtitle={subtitle} buttons={<Frame t={t} />} back={back}><NotHere t={t} s={s} /></CustomerShell>;
  const side = s.tab === "menu" ? <OrderCard t={t} lang={lang} o={s.o} onPlace={() => void s.placeOrder()} />
    : s.tab === "bill" ? <><SideHead {...P} of="bill" /><div className={styles.side}><div className={ui.inset}><AskRow {...P} first /><PayRow {...P} /></div><LeaveRow t={t} s={s} /></div></>
    : s.tab === "gifts" ? <><SideHead {...P} of="gifts" /><div className={styles.side}><GiftCard {...P} /></div></>
    : <ChatPane {...P} />;
  return (
    <CustomerShell t={t} rtl={rtl} layout={layout} help={tableHelp} title={title} subtitle={subtitle} buttons={<Frame t={t} />} back={back}
      top={<><Tabs t={t} s={s} />{s.tab === "menu" && <NotTaking t={t} o={s.o} />}</>} contentKey={s.tab} detail={side}>
      {s.tab === "menu" && <Waiting {...P} />}
      {s.tab === "menu" && <div className={menu.split}><SectionRail t={t} lang={lang} o={s.o} /><div className={menu.pane}><MenuList t={t} lang={lang} o={s.o} /></div></div>}
      {/* the bill tab on a wide page: your orders waiting beside the bill, not one under the other across the width */}
      {s.tab === "bill" && (s.waiting.length ? <div className={styles.billCols}><div className={ui.stack}><Waiting {...P} /></div><div className={ui.stack}><BillLines {...P} withRows={false} /></div></div>
        : <div className={`${ui.stack} ${styles.billOnly}`}><BillLines {...P} withRows={false} /></div>)}
      {s.tab === "gifts" && <Wishes {...P} />}
      {s.tab === "chat" && <People t={t} s={s} large />}
      <TableWindows {...P} />
    </CustomerShell>
  );
}
