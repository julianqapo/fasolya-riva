// apps/customer/app/[slug]/(restaurant)/table/table.sections.tsx — the table page's parts, exactly as the Fresh layout
// draws them (parked/apple-design/customer.html): the four tabs (Menu, Bill, Gifts, Chat with how many ask to chat), the
// orders waiting for the place, the bill with Ask for the bill and Leave table as rows, the gift card and the wishes
// here, "Open to chat" (the same row as Account's), the people here with each one's state and answer buttons, the chat, and the windows (leave, make a wish, gift a
// wish). Props in, callbacks out; no data access.
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useEffect, useLayoutEffect, useRef } from "react";
import { Armchair, Check, ChevronRight, Clock, Gift, Lock, LogOut, MessageCircle, QrCode as QrIcon, Receipt, UserPlus, Wallet, X } from "lucide-react";
import { Input } from "@fasolya/ui/components/Input";
import { Button } from "../../../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { Choice } from "@fasolya/ui/components/Choice";
import { Switch } from "@fasolya/ui/components/Switch";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { Icon } from "@fasolya/ui/components/Icon";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { QrCode } from "@fasolya/ui/components/QrCode";
import type { Language } from "@fasolya/ui/i18n";
import type { Person, PayMethod } from "@fasolya/services/customer";
import { Empty, Failure, Loading, PageFailure } from "../../../ui.tsx";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { clock, money, word } from "../../../format.ts";
import type { T } from "../../../customer-shell.tsx";
import { TABS, type Tab } from "./table.address.ts";
import type { TableState } from "./table.logic.ts";
import ui from "../../../ui.module.css";
import styles from "./table.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: TableState };
type P = Omit<ViewProps, "rtl">;


/** The three ways to pay online, by their own names (brand names, never translated). */
const PAY_NAME: Record<PayMethod, string> = { zaincash: "ZainCash", fastpay: "FastPay", qicard: "Qi Card" };
export function Tabs({ t, s }: { t: T; s: TableState }) {
  const asks = s.chats.filter((c) => c.status === "requested" && !c.askedByMe).length;
  return (
    <div className={styles.tabs}>
      <Choice label={t("tabs_label")} hideLabel fill segmented value={s.tab} onPick={(v) => s.setTab(v as Tab)} data-help="table-tab"
        options={TABS.map((k) => ({ id: k, label: t(`tab.${k}`), count: k === "chat" ? asks : 0 }))} />
    </div>
  );
}

/** "Table 5", or "Your table" when the seat has no table number (joined by a shared link): never "Table " with a blank. */
const tableName = (t: T, place: string | null | undefined) => (place ? t("table_n", { n: place }) : t("your_table"));

/** The page's head, as designed: "Table 5", "At Riva · since 20:40", Back to Places. */
export function head({ t, lang, s }: P) {
  const name = s.o.place?.name ?? "";
  return {
    title: tableName(t, s.seat?.place),
    subtitle: s.seat && name ? t("at_since", { name, time: clock(s.seat.since, lang) }) : "",
    back: { label: t("to_places"), onBack: () => s.back() },
  };
}

/** Not seated here (or still loading, or not read): what to do instead. A place or a seat that could not be read says so:
 *  "You are not at a table" is said only when the cloud answered it. */
export function NotHere({ t, s }: { t: T; s: TableState }) {
  if (s.error && s.seat === undefined) return <PageFailure text={t(s.error)} code={s.error} onRetry={() => void s.retry()} t={t} />;
  if (s.o.loadError && s.o.place === undefined) return <PageFailure text={t(s.o.loadError)} code={s.o.loadError} onRetry={() => void s.retry()} t={t} />;
  if (s.seat === undefined || s.o.place === undefined) return <Loading t={t} />;
  return <Empty icon={Armchair} title={t("not_here.title")} line={t("not_here.line")} />;
}

const money0 = (s: TableState) => s.o.place?.currency ?? { code: "", symbol: "" };
const dishName = (s: TableState, id: number, lang: Language) => word(s.o.dishes.find((d) => d.id === id)?.name, lang) || `#${id}`;

export function Waiting({ t, lang, s }: P) {
  if (!s.waiting.length) return null;
  return (
    <>
      <h2 className={ui.area}>{t("orders_at", { name: s.o.place?.name ?? "" })}</h2>
      <div className={`${ui.list} ${ui.cards} ${styles.waitGrid}`}>
      {s.waiting.map((w) => {
        const open = w.status === "pending";
        return (
          <div key={w.group} className={`${ui.inset} ${styles.wait} ${open ? "" : styles.refused}`}>
            <div className={styles.whead}><i className={`${styles.dot} ${open ? styles.dotO : styles.dotX}`} />
              <span className={ui.grow}>{t("sent_at", { time: clock(w.createdAt, lang) })} · {t(open ? "waiting_approval" : w.status === "rejected" ? "not_accepted" : "not_answered")}</span>
            </div>
            {!open && <p className={styles.why}>{w.rejectedReason ? `${w.rejectedReason}. ` : ""}{t("refused_line")}</p>}
            {w.lines.map((l, n) => (
              <div key={n} className={ui.row}><span className={ui.qty}>{l.quantity}</span><span className={ui.grow}>{word(l.product, lang)}{l.note && <span className={ui.lineNote} dir="auto">{l.note}</span>}</span>
                <span className={ui.amt}>{money(l.quantity * l.price, money0(s), lang)}</span></div>
            ))}
            {open && <button type="button" className={`${styles.link} ${styles.red}`} data-help="cancel-waiting" onClick={() => void s.cancelOrder(w.group)}>
              <Icon icon={X} size={16} /><span className={ui.grow}>{t("cancel_this_order")}</span>
            </button>}
          </div>
        );
      })}
      </div>
    </>
  );
}

/** Large screens: the head of the card beside the list, as designed (the bill's total, or your gift). */
export function SideHead({ t, lang, s, of }: P & { of: "bill" | "gifts" }) {
  return of === "bill"
    ? <div className={ui.head}><div className={ui.sub}>{s.seat?.place ? t("total_head", { n: s.seat.place }) : t("total_head_nt")}</div><b className={ui.amt}>{s.bill ? money(s.bill.total, money0(s), lang) : <Skeleton width={96} height={18} radius={6} />}</b></div>
    : <div className={ui.head}><div className={ui.sub}>{t("at_place", { name: s.o.place?.name ?? "" })}</div><b>{t("your_gift")}</b></div>;
}

export function BillLines({ t, lang, s, withRows }: P & { withRows: boolean }) {
  const b = s.bill;
  // not read yet, or could not be read: never an empty bill with a total of 0
  if (!b) return <><h2 className={ui.area}>{t("your_bill")}</h2>{s.error ? <Failure text={t(s.error)} code={s.error} onRetry={() => void s.retry()} t={t} /> : <Loading t={t} count={2} />}</>;
  const shown = s.billShown ?? { lines: b.lines, total: b.total };
  return (
    <>
      <h2 className={ui.area}>{t("your_bill")}</h2>
      {/* the whole table, or only the dishes ordered from this phone (0292): a guest leaving early sees what is theirs */}
      <div className={styles.billFilter}>
        <Choice label={t("bill_filter")} hideLabel fill segmented value={s.onlyMine ? "mine" : "all"} onPick={(v) => s.setOnlyMine(v === "mine")}
          data-help="bill-filter" options={[{ id: "all", label: t("bill_all") }, { id: "mine", label: t("bill_mine") }]} />
      </div>
      {/* the dishes scroll inside the card; the total and Ask for the bill stay in view */}
      <div className={`${ui.inset} ${ui.stack} ${styles.billCard}`}>
        {shown.lines.length > 0 && <div className={`${ui.list} ${styles.billLines}`}>{shown.lines.map((l, n) => (
          <div key={n} className={ui.row}><span className={ui.qty}>{l.quantity}</span><span className={ui.grow}>{dishName(s, l.idProduct, lang)}</span>
            <span className={ui.amt}>{money(l.quantity * l.price, money0(s), lang)}</span></div>
        ))}</div>}
        <Reveal show={s.onlyMine && shown.lines.length === 0} gap={0}><div className={ui.row}><span className={ui.sub}>{t("bill_mine_none")}</span></div></Reveal>
        <div className={ui.row}><b className={ui.grow}>{t(s.onlyMine ? "bill_mine_total" : "total_so_far")}</b><b className={ui.amt}>{money(shown.total, money0(s), lang)}</b></div>
        {withRows && <AskRow t={t} lang={lang} s={s} />}
        {withRows && <PayRow t={t} lang={lang} s={s} />}
      </div>
      <OnlinePaid t={t} lang={lang} s={s} />
    </>
  );
}

/** Pay online (ONLINE PAYMENT GATEWAY RULE, 0296): offered when the place takes ZainCash and something is left to pay. */
export function PayRow({ t, lang, s, first }: P & { first?: boolean }) {
  const b = s.bill;
  // shown while something is left or still pending, so a guest always sees where the bill stands (0339)
  if (!b?.payOnline || (s.payAmounts.full <= 0 && s.payAmounts.pending <= 0)) return null;
  return (
    <button type="button" className={`${styles.link} ${first ? styles.first : ""}`} data-help="pay-online" onClick={() => s.openWin("pay")}>
      <Icon icon={Wallet} size={16} /><span className={ui.grow}>{t("pay.online")}</span>
      <span className={ui.sub}>{s.payAmounts.full > 0 ? money(s.payAmounts.full, money0(s), lang) : t("pay.pending")}</span><span className={`${ui.sub} ${styles.next}`}><Icon icon={ChevronRight} size={16} /></span>
    </button>
  );
}

/** My own online payments on this bill, newest first: paid, waiting at ZainCash, or failed. */
function OnlinePaid({ t, lang, s }: P) {
  const online = s.bill?.online ?? [];
  return (
    <Reveal show={online.length > 0} gap={0}>
      <h2 className={ui.area}>{t("pay.mine_title")}</h2>
      <div className={`${ui.inset} ${ui.list} ${styles.onlineList}`}>{online.map((p) => (
        <div key={p.id} className={ui.row}><Icon icon={p.status === "paid" ? Check : p.status === "pending" ? Clock : X} size={16} />
          <span className={ui.grow}>{t(`pay.status.${p.status}`)}<span className={ui.sub}> · {clock(p.at, lang)}</span></span>
          <span className={ui.amt}>{money(p.amount, money0(s), lang)}</span></div>
      ))}</div>
    </Reveal>
  );
}

export function AskRow({ t, lang, s, first }: P & { first?: boolean }) {
  const asked = s.bill?.askedAt;
  return asked ? (
    <div className={`${styles.link} ${styles.done} ${first ? styles.first : ""}`}>
      <Icon icon={Clock} size={16} /><div className={ui.grow}>{t("asked_at", { time: clock(asked, lang) })}<div className={ui.sub}>{t("waiter_coming")}</div></div>
    </div>
  ) : (
    <button type="button" className={`${styles.link} ${first ? styles.first : ""}`} data-help="ask-bill" onClick={() => void s.askForBill()}>
      <Icon icon={Receipt} size={16} /><span className={ui.grow}>{t("ask_for_bill")}</span><span className={`${ui.sub} ${styles.next}`}><Icon icon={ChevronRight} size={16} /></span>
    </button>
  );
}

export function LeaveRow({ t, s }: { t: T; s: TableState }) {
  return (
    <div className={`${ui.inset} ${styles.leave}`}>
      {s.inviteLink && <button type="button" className={`${styles.link} ${styles.first}`} data-help="invite" onClick={() => s.openWin("invite")}>
        <Icon icon={UserPlus} size={16} /><span className={ui.grow}>{t("invite")}</span>
      </button>}
      <button type="button" className={`${styles.link} ${styles.red} ${s.inviteLink ? "" : styles.first}`} data-help="leave" onClick={() => s.openWin("leave")}>
        <Icon icon={LogOut} size={16} flip /><span className={ui.grow}>{t("leave_table")}</span>
      </button>
    </div>
  );
}

export function GiftCard({ t, lang, s }: P) {
  const g = s.giftThisMonth, w = s.myWish;
  // still loading my orders, or failed before loading: never a state that may be wrong ("unused" + Make a wish) nor an eternal skeleton
  if (!s.giftReady) return s.error ? <Failure text={t(s.error)} code={s.error} onRetry={() => void s.retry()} t={t} /> : (
    <div className={`${ui.inset} ${styles.gift}`} aria-busy="true">
      <div className={styles.gtop}><span className={styles.gic}><Icon icon={Gift} size={18} /></span>
        <div className={`${ui.grow} ${ui.skelLines}`}><Skeleton width={120} height={14} radius={4} /><Skeleton width={180} height={12} radius={4} /></div></div>
    </div>
  );
  return (
    <div className={`${ui.inset} ${styles.gift} ${g ? styles.used : ""}`}>
      <div className={styles.gtop}>
        <span className={styles.gic}><Icon icon={Gift} size={18} /></span>
        <div className={ui.grow}>
          {g ? <><b>{t("gift.used")}</b><span className={ui.sub}>{g.gifterTable
              ? t("gift.used_line_table", { dish: word(g.lines[0]?.product, lang), table: g.gifterTable })
              : t("gift.used_line", { dish: word(g.lines[0]?.product, lang) })}</span></>
            // gifted, waiting for staff: say so, and offer no Cancel (the database refuses it: WISH_ALREADY_GIFTED)
            : w?.gifted ? <><b>{t("gift.gifted", { dish: word(w.lines[0]?.product, lang) })}</b><span className={ui.sub}>{w.gifterTable
              ? t("gift.gifted_line_table", { table: w.gifterTable }) : t("gift.gifted_line")}</span></>
            : w ? <><b>{t("gift.wished", { dish: word(w.lines[0]?.product, lang) })}</b><span className={ui.sub}>{t("gift.wished_line")}</span></>
            : <><b>{t("gift.unused")}</b><span className={ui.sub}>{t("gift.unused_line")}</span></>}
        </div>
      </div>
      {!g && !w?.gifted && (w ? (
        <button type="button" className={`${styles.link} ${styles.red}`} data-help="cancel-wish" onClick={() => void s.cancelWish()}>
          <Icon icon={X} size={16} /><span className={ui.grow}>{t("cancel_wish")}</span>
        </button>
      ) : (
        <button type="button" className={styles.link} data-help="make-wish" onClick={() => s.openWin("wish")}>
          <Icon icon={Gift} size={16} /><span className={ui.grow}>{t("make_wish")}</span><span className={`${ui.sub} ${styles.next}`}><Icon icon={ChevronRight} size={16} /></span>
        </button>
      ))}
    </div>
  );
}

export function Wishes({ t, lang, s }: P) {
  if (!s.giftReady) return <><h2 className={ui.area}>{t("wishes_here")}</h2>{s.error ? <Failure text={t(s.error)} code={s.error} onRetry={() => void s.retry()} t={t} /> : <Loading t={t} count={2} />}</>;
  return (
    <>
      <h2 className={ui.area}>{t("wishes_here")}</h2>
      <div className={`${ui.inset} ${ui.list} ${styles.cards}`}>
        {s.wishes.length ? s.wishes.map((w) => {
          const d = s.o.dishes.find((x) => x.id === w.idProduct);
          const photo = d?.photos[0] ? s.o.photos[d.photos[0]] : undefined;
          return (
            <div key={w.id} className={ui.row}>
              <span className={styles.ph}>
                {/* eslint-disable-next-line @next/next/no-img-element -- a photo already made small on upload */}
                {photo ? <img src={photo} alt="" /> : word(d?.name, lang).slice(0, 1)}
              </span>
              <div className={ui.grow}>{w.table ? t("wisher", { name: w.nickname, table: w.table }) : w.nickname}
                <div className={ui.sub}>{t("wishes_for", { dish: word(d?.name, lang) })}{d ? ` · ${money(d.price, money0(s), lang)}` : ""}</div></div>
              <Button data-help="gift-it" onClick={() => s.openWin({ gift: w })}>{t("gift_it")}</Button>
            </div>
          );
        }) : <div className={`${ui.row} ${styles.emptyCard}`}><span className={ui.sub}>{t("no_wishes")}</span></div>}
      </div>
    </>
  );
}

function state(s: TableState, p: Person): "none" | "sent" | "in" | "chat" | "declined" {
  const c = s.chatOf(p.idJoin);
  if (!c) return "none";
  if (c.status === "accepted") return "chat";
  if (c.status === "declined") return "declined";
  return c.askedByMe ? "sent" : "in";
}

export function People({ t, s, large }: { t: T; s: TableState; large: boolean }) {
  const DOT = { none: styles.dotG, chat: styles.dotG, sent: styles.dotO, in: styles.dotO, declined: styles.dotX };
  return (
    <>
      {/* the same row as Account → Chats (one look for one thing), so a seated customer can go hidden without leaving */}
      {s.chatOn !== null && <div className={ui.inset}>
        <div className={ui.row}>
          <div className={ui.grow}>{t("chat_on")}<div className={ui.sub}>{t(s.chatOn ? "chat_on.hint_on" : "chat_on.hint_off")}</div></div>
          <Switch data-help="chat-switch" on={s.chatOn} label={t("chat_on")} hideLabel disabled={s.busy} touch onChange={(on) => void s.setChat(on)} />
        </div>
      </div>}
      <h2 className={ui.area}>{t("people_here")}</h2>
      {!s.giftReady ? (s.error ? <Failure text={t(s.error)} code={s.error} onRetry={() => void s.retry()} t={t} /> : <Loading t={t} count={2} />) : (
      <div className={`${ui.inset} ${ui.list} ${styles.cards}`}>
        {s.people.length ? s.people.map((p) => {
          const st = state(s, p), c = s.chatOf(p.idJoin);
          const picked = large && !!c && s.chat?.id === c.id;
          return (
            <div key={p.idJoin} className={`${ui.row} ${styles.person} ${st === "declined" ? styles.off : ""} ${picked ? `${ui.sel} ${styles.selCard}` : ""}`}>
              <span className={styles.av}>{p.nickname.slice(0, 1)}</span>
              <div className={ui.grow}>{p.nickname}
                <div className={`${ui.sub} ${styles.state}`}>{p.table ? <>{t("table_n", { n: p.table })} · </> : null}<i className={`${styles.dot} ${DOT[st]}`} />{t(`state.${st}`)}</div></div>
              <span className={styles.btns}>
                {st === "none" && <Button data-help="ask-chat" onClick={() => s.ask(p)}>{t("ask_chat")}</Button>}
                {st === "chat" && c && <Button variant="primary" data-help="open-chat" onClick={() => s.openChat(c)}>{t("open")}</Button>}
                {st === "in" && c && <>
                  <button type="button" className={styles.round} data-help="answer-chat" aria-label={t("decline")} onClick={() => void s.answer(c, false)}><Icon icon={X} size={16} /></button>
                  <button type="button" className={`${styles.round} ${styles.yes}`} data-help="answer-chat" aria-label={t("accept")} onClick={() => void s.answer(c, true)}><Icon icon={Check} size={16} /></button>
                </>}
              </span>
            </div>
          );
        }) : <div className={`${ui.row} ${styles.emptyCard}`}><span className={ui.sub}>{t("no_people")}</span></div>}
      </div>)}
      <p className={ui.note}>{t("chat_note")}</p>
    </>
  );
}

/** The open chat: who it is with, Block, the messages (50 at a time, the 50 before at the top), the box to write. */
export function ChatPane({ t, lang, s }: P) {
  const c = s.chat;
  // the newest message is always in view: on opening the chat, on a message that arrives, and on one the customer sends
  // (owner, 2026-11-29); a smooth glide unless the person asked for less motion
  const box = useRef<HTMLDivElement>(null);
  const last = s.messages?.at(-1)?.id, first = s.messages?.[0]?.id;
  const calm = useReduceMotion();
  useEffect(() => {
    box.current?.scrollTo({ top: box.current.scrollHeight, behavior: calm ? "auto" : "smooth" });
  }, [last, c?.id, calm]);
  // older messages put above leave the ones on screen where they are (owner, 2026-12-19): the box moves down by as much as the
  // message that was first moved down. Why: without it the chat jumped 50 messages each time the customer reached the top.
  // The browser's own anchoring is off (table.module.css .msgs), so the move is never made twice.
  const seen = useRef<{ chat?: number; first?: number; at?: number }>({});
  useLayoutEffect(() => {
    const el = box.current, was = seen.current;
    const at = (m: number | undefined) => m === undefined ? undefined : el?.querySelector<HTMLElement>(`[data-message="${m}"]`)?.offsetTop;
    const now = first !== undefined && was.first !== undefined && first < was.first && was.chat === c?.id ? at(was.first) : undefined;
    if (el && now !== undefined && was.at !== undefined) el.scrollTop += now - was.at;
    seen.current = { chat: c?.id, first, at: at(first) };
  });
  // scrolling up near the top asks for the 50 before; the glide down on opening never does (it scrolls down). 50 that do not
  // fill the box ask at once, since there is nothing to scroll.
  const top = useRef(0);
  const scrolled = (el: HTMLDivElement) => {
    const up = el.scrollTop < top.current;
    top.current = el.scrollTop;
    if (up && el.scrollTop < 200) s.showOlder();
  };
  const { older, showOlder } = s;
  useEffect(() => {
    const el = box.current;
    if (el && older && el.scrollHeight <= el.clientHeight) showOlder();
  }, [first, older, showOlder]);
  if (!c || c.status !== "accepted")
    return <><div className={ui.head}><div className={ui.sub}>{s.o.place?.name}</div><b>{t("chat")}</b></div>
      <div className={ui.lines}><Empty icon={MessageCircle} title={t("no_chat.title")} line={t("no_chat.line")} /></div></>;
  return (
    <>
      <div className={styles.chatHead}>
        <span className={styles.av}>{c.nickname.slice(0, 1)}</span>
        <div className={ui.grow}><b>{c.nickname}</b><span className={ui.sub}>{c.table ? <>{t("table_n", { n: c.table })} · </> : null}{t("deleted_when_leave")}</span></div>
        <Button data-help="block" onClick={() => s.block(c)}>{t("block")}</Button>
      </div>
      {/* the six pictures both people compare (CHAT ENCRYPTION RULE): the same on both phones, nobody else can read this chat */}
      <div className={styles.lockCode} role="note" aria-label={t("lock.title")}>
        <Icon icon={Lock} size={14} />
        {s.code ? <><span className={styles.lockPics} aria-label={s.code.join(" ")}>{s.code.join(" ")}</span>
          <span className={ui.sub}>{t("lock.line", { name: c.nickname })}</span></>
          : <span className={ui.sub}>{t("lock.waiting", { name: c.nickname })}</span>}
      </div>
      <div className={styles.msgs} ref={box} onScroll={(e) => scrolled(e.currentTarget)}>
        {!s.messages ? (s.chatError ? <Failure text={t(s.chatError)} code={s.chatError} onRetry={() => void s.retryChat()} t={t} /> : <Loading t={t} count={2} />)
          : s.messages.length ? <>
            {/* above the first message: placeholders while older ones wait, then the chat's start, so nothing more is looked for */}
            {s.older ? <Loading t={t} count={1} /> : <p className={`${ui.sub} ${styles.chatStart}`}>{t("chat_start", { name: c.nickname })}</p>}
            {s.messages.map((m) => (
              <div key={m.id} data-message={m.id} className={`${styles.bub} ${m.mine ? styles.me : styles.them}`}>{m.body === null ? <span className={styles.lockedText}>{t("lock.elsewhere")}</span> : <span dir="auto">{m.body}</span>}<em>{clock(m.at, lang)}</em></div>
            ))}
          </> : <p className={ui.sub}>{t("say_hello", { name: c.nickname })}</p>}
      </div>
      <form className={styles.compose} onSubmit={(e) => { e.preventDefault(); void s.send(); }}>
        <input dir="auto" value={s.draft} maxLength={1000} placeholder={t("message_to", { name: c.nickname })} onChange={(e) => s.setDraft(e.target.value)} />
        <Button type="submit" variant="primary" data-help="send" disabled={!s.draft.trim()} loading={s.busy}>{t("send")}</Button>
      </form>
    </>
  );
}

export function TableWindows({ t, lang, s }: P) {
  const p = s.o.place;
  const gift = s.win && typeof s.win === "object" ? s.win.gift : null;
  const shownGift = useLast(gift);
  const d = shownGift ? s.o.dishes.find((x) => x.id === shownGift.idProduct) : null;
  // slides in, never pops; a provider's failure names the one chosen ("Qi Card didn't answer"), never always ZainCash
  const err = <Reveal show={!!s.winError}><p className={`${ui.err} ${ui.flush}`} role="alert">{s.winError ? t(s.winError, { provider: PAY_NAME[s.payMethod ?? "zaincash"] }) : ""}</p></Reveal>;
  return (
    <>
      <Modal open={s.win === "leave"} onClose={s.closeWin} title={t("leave_q")} icon={LogOut} tone="danger" context={tableName(t, s.seat?.place)} closeLabel={t("close")} help={null}
        footer={<><Button touch data-help="obvious" onClick={s.closeWin}>{t("stay")}</Button>
          <Button touch variant="danger" data-help="leave" loading={s.busy} onClick={() => void s.leave()}>{t("leave_table")}</Button></>}>
        <div className={ui.form}>
          <ol className={ui.steps}><li>{t("leave.1")}</li><li>{t("leave.2")}</li><li>{t("leave.3")}</li></ol>
          {err}
        </div>
      </Modal>
      {/* Pay online: three choices (owner, 2026-12-13): all that is left, my dishes, or an amount I type; the way to pay when the
          place has more than one (0299); then that provider's page */}
      <Modal open={s.win === "pay"} onClose={s.closeWin} title={t("pay.online")} icon={Wallet} context={tableName(t, s.seat?.place)} closeLabel={t("close")}
        help={null}
        footer={<Button touch variant="primary" data-help="pay-go" loading={s.busy} disabled={s.payAmounts.full <= 0} onClick={() => void s.startPay()}>{t("pay.go", { name: PAY_NAME[s.payMethod ?? "zaincash"] })}</Button>}>
        <div className={ui.form}>
          {/* where the bill stands before anyone pays (owner, 2026-12-15): the total, what is paid, what is pending until it
              is confirmed, and what is left, so a guest knows exactly what they will be charged and never guesses */}
          {s.bill && <div className={`${ui.inset} ${ui.list}`}>
            <div className={ui.row}><span className={ui.grow}>{t("pay.bill_total")}</span><span className={ui.amt}>{money(s.bill.total, money0(s), lang)}</span></div>
            <Reveal show={s.bill.paid > 0} gap={0}>
              <div className={ui.row}><span className={ui.grow}>{t("pay.status.paid")}</span><span className={ui.amt}>{money(s.bill.paid, money0(s), lang)}</span></div>
            </Reveal>
            <Reveal show={s.payAmounts.pending > 0} gap={0}>
              <div className={ui.row}><Icon icon={Clock} size={16} /><span className={ui.grow}>{t("pay.pending")}</span>
                <span className={ui.amt}>{money(s.payAmounts.pending, money0(s), lang)}</span></div>
            </Reveal>
            <div className={ui.row}><b className={ui.grow}>{t("pay.left")}</b><b className={ui.amt}>{money(s.payAmounts.full, money0(s), lang)}</b></div>
          </div>}
          <Reveal show={s.payAmounts.pending > 0} gap={0}>
            <p className={ui.advice}>{t(s.payAmounts.full > 0 ? "pay.wait_advice" : "pay.all_pending")}</p>
          </Reveal>
          {s.payMethods.length > 1 && <Choice label={t("pay.with")} value={s.payMethod ?? "zaincash"} data-help="pay-method" fill touch
            onPick={(v) => s.setPay({ method: v as PayMethod })} options={s.payMethods.map((m) => ({ id: m, label: PAY_NAME[m] }))} />}
          <Reveal show={s.payAmounts.full > 0} gap={0}>
          <Choice label={t("pay.how_much")} value={s.pay.choice} data-help="pay-choice" fill touch onPick={(v) => s.setPay({ choice: v as "full" | "mine" | "custom" })}
            options={[{ id: "full", label: t("pay.full") }, { id: "mine", label: t("pay.mine") }, { id: "custom", label: t("pay.custom") }]} />
          </Reveal>
          <Reveal show={s.payAmounts.full > 0 && s.pay.choice !== "custom"} gap={0}>
            <div className={ui.row}><b className={ui.grow}>{t(s.pay.choice === "full" ? "pay.full_line" : "pay.mine_line")}</b>
              <b className={ui.amt}>{money(s.pay.choice === "full" ? s.payAmounts.full : s.payAmounts.mine, money0(s), lang)}</b></div>
          </Reveal>
          <Reveal show={s.payAmounts.full > 0 && s.pay.choice === "custom"} gap={0}>
            <Input label={t("pay.amount", { max: money(s.payAmounts.full, money0(s), lang) })} touch inputMode="numeric" dir="ltr" value={s.pay.amount}
              onChange={(e) => s.setPay({ amount: e.target.value })} />
          </Reveal>
          <p className={ui.sub}>{t("pay.note", { name: PAY_NAME[s.payMethod ?? "zaincash"] })}</p>
          {err}
        </div>
      </Modal>
      <Modal open={s.win === "invite"} onClose={s.closeWin} title={t("invite")} icon={QrIcon} context={tableName(t, s.seat?.place)} closeLabel={t("close")} help={null}
        footer={<Button touch variant="primary" data-help="obvious" onClick={() => s.copyInvite()}>{t("copy_link")}</Button>}>
        <div className={ui.form}>
          <div className={styles.qr}>{s.inviteLink && <QrCode text={s.inviteLink} label={t("invite_qr")} size={220} />}</div>
          <ol className={ui.steps}><li>{t("invite.1")}</li><li>{t("invite.2")}</li></ol>
        </div>
      </Modal>
      <Modal open={s.win === "wish"} onClose={s.closeWin} title={t("make_wish")} icon={Gift} context={tableName(t, s.seat?.place)} closeLabel={t("close")} help={null} wide
        footer={<><Button touch data-help="obvious" onClick={s.closeWin}>{t("cancel")}</Button>
          <Button touch variant="primary" data-help="wish-ok" disabled={s.wishPick === null} loading={s.busy} onClick={() => void s.makeWish()}>{t("wish_for_it")}</Button></>}>
        <div className={ui.form}>
          <p className={`${ui.sub} ${ui.flush}`}>{t("wish_line")}</p>
          <div className={styles.wishgrid}>
            {s.o.dishes.filter((x) => x.available).map((x) => (
              <button key={x.id} type="button" className={`${styles.wishpick} ${s.wishPick === x.id ? styles.sel : ""}`} data-help="wish-pick" onClick={() => s.setWishPick(x.id)}>
                <span className={styles.wishph}>
                  {/* eslint-disable-next-line @next/next/no-img-element -- a photo already made small on upload */}
                  {x.photos[0] && s.o.photos[x.photos[0]] ? <img src={s.o.photos[x.photos[0]]} alt="" /> : word(x.name, lang).slice(0, 1)}
                </span>
                <b>{word(x.name, lang)}</b>{p && <em>{money(x.price, p.currency, lang)}</em>}
              </button>
            ))}
          </div>
          {err}
        </div>
      </Modal>
      <Modal open={!!gift} onClose={s.closeWin} title={t("gift_q", { dish: word(d?.name, lang), name: shownGift?.nickname ?? "" })} icon={Gift}
        context={s.seat?.place ? tableName(t, s.seat.place) : t("gift_context")} closeLabel={t("close")} help={null}
        footer={<><Button touch data-help="obvious" onClick={s.closeWin}>{t("not_now")}</Button>
          <Button touch variant="primary" data-help="gift-it" loading={s.busy} onClick={() => gift && void s.gift(gift)}>{t("gift_it")}</Button></>}>
        <div className={ui.form}>
          <ol className={ui.steps}>
            {/* a bill with no table (from a booking, say) gets the lines without one, never "table ." */}
            <li>{s.seat?.place ? t("gift.1", { price: d && p ? money(d.price, p.currency, lang) : "", table: s.seat.place })
              : t("gift.1_nt", { price: d && p ? money(d.price, p.currency, lang) : "" })}</li>
            <li>{shownGift?.table ? t("gift.2", { table: shownGift.table }) : t("gift.2_nt", { name: shownGift?.nickname ?? "" })}</li>
            <li>{s.seat?.place ? t("gift.3", { name: shownGift?.nickname ?? "", table: s.seat.place }) : t("gift.3_nt", { name: shownGift?.nickname ?? "" })}</li>
          </ol>
          {err}
        </div>
      </Modal>
    </>
  );
}
