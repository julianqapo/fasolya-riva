// apps/customer/app/menu-parts.tsx — a place's menu and the order being built, drawn the same on the place's page and
// the table page's Menu tab, exactly as the Fresh layout draws them (parked/apple-design/customer.html): the place's band
// (large screens), how you order and where it goes, the sections (chips on the phone, a list on the side on large
// screens), the list / cards switch, each dish (a row: name, the line under it, price, photo; or a card: its photos to
// slide on top, name and price), its amount (+, then − 2 +), the big view of its photos (PhotoWindow, sliding with the shared PhotoSlides), the order card with each dish's note for the kitchen
// and its window, a delivery's phone and address (chosen by the customer in their windows, never picked for them), the
// phone's floating bar.
// Props in, callbacks out; no data access. Their words: the app dictionary app/i18n/ (withMenu); their buttons' marks: each page's help.ts; their windows' help: menuWindows (menu-help.ts).
import { useEffect, useId, useRef, useState } from "react";
import { AnimatePresence, m } from "motion/react";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { duration, easing } from "@fasolya/ui/motion";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { PhotoSlides } from "@fasolya/ui/components/PhotoSlides";
import { ViewSwitch as ListCards } from "@fasolya/ui/components/ViewSwitch";
import { menuWindows } from "./menu-help.ts";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Button } from "./ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Input } from "@fasolya/ui/components/Input";
import type { Language } from "@fasolya/ui/i18n";
import type { OrderType } from "@fasolya/services/customer";
import type { OrderState } from "./order.logic.ts";
import { money, word } from "./format.ts";
import { Empty, Loading, Logo, PageFailure } from "./ui.tsx";
import { Check, Images, MapPin, MessageSquareText, Phone, ShoppingBag, UtensilsCrossed } from "lucide-react";
import { AddressFields, PhoneFields } from "./contact-parts.tsx";
import type { Address } from "@fasolya/services/customer";
import { NOTE_MAX } from "./order.notes.ts";
import type { T } from "./customer-shell.tsx";
import ui from "./ui.module.css";
import styles from "./menu.module.css";

type P = { t: T; lang: Language; o: OrderState };

/** An address in one line: street, building, city. */
const addressLine = (a: Address, lang: Language) => [a.street, a.unit, word(a.city, lang)].filter(Boolean).join(", ");

/** Where the order goes, in one line: the table, pick it up, or the address the customer chose. */
export function whereLine({ t, lang, o }: P): string {
  const p = o.place;
  if (!p) return "";
  if (o.kind === "on_site") return !o.atTable ? t("where.scan") : o.seat?.place ? t("where.table", { n: o.seat.place }) : t("where.table_any");
  if (o.kind === "takeaway") return t("where.pick_up", { name: p.name });
  return o.address && o.contact ? t("where.delivery", { street: [o.address.street, word(o.address.city, lang)].filter(Boolean).join(", ") })
    : t("where.choose_details");
}

/** What the menu read again changed in the order (order.fresh.ts): the dishes taken out, then the ones with another price. */
function changedLine({ t, lang, o }: P): string {
  const names = (ds: { name: Parameters<typeof word>[0] }[]) => ds.map((d) => word(d.name, lang)).join(", ");
  const c = o.changed;
  if (!c) return "";
  return [c.gone.length ? t("menu.gone", { names: names(c.gone) }) : "", c.repriced.length ? t("menu.repriced", { names: names(c.repriced) }) : ""].filter(Boolean).join(" ");
}

export function KindSwitch({ t, o }: { t: T; o: OrderState }) {
  if (o.kinds.length < 2) return null;
  return <Choice label={t("how")} hideLabel fill segmented value={o.kind} onPick={(k) => o.setKind(k as OrderType)} data-help="kind"
    options={o.kinds.map((k) => ({ id: k, label: t(`kind.${k}`) }))} />;
}

/** Under the place's name, or the table page's tabs, while the place takes no orders from the app: why its dishes have no +. */
export function NotTaking({ t, o }: { t: T; o: OrderState }) {
  return o.place && !o.place.takesOrders ? <p className={styles.closed}>{t("not_taking", { name: o.place.name })}</p> : null;
}

/** Large screens: the place's band over the menu: its logo and name (the pin star after it), what it is. How you order sits
 *  in the order itself, which shows only once a dish is in it (owner, 2026-12-20: a visitor who cannot order sees no order). */
export function Cover({ t, lang, o, star }: P & { star?: React.ReactNode }) {
  const p = o.place!;
  return (
    <>
      <div className={styles.cover}>
        <Logo id={p.id} name={p.name} className={styles.logo} />
        <div className={ui.grow}>
          <div className={styles.coverName}>{p.name}{star}</div>
          <span className={ui.sub}>{[t(`kind_of.${p.type}`), p.city ? word(p.city, lang) : null].filter(Boolean).join(" · ")}</span>
        </div>
      </div>
      <NotTaking t={t} o={o} />
    </>
  );
}

/** The chosen section's colour, behind its words: it glides to the next one chosen (owner, 2026-12-07: the chips and the
 *  rail slide as the switches do). One per list (`id`), so the phone's chips and the rail never trade theirs. */
function SlideMark({ id, className }: { id: string; className: string }) {
  const reduce = useReduceMotion();
  return <m.span layoutId={id} className={className} transition={{ duration: (reduce ? 0 : duration.base) / 1000, ease: easing.out }} aria-hidden />;
}

/** Resets a SlideMark's layoutId when direction (LTR/RTL) or container width changes, preventing stale glide artifacts. */
function useLayoutMark(ref: React.RefObject<HTMLElement | null>) {
  const base = useId();
  const [gen, setGen] = useState(0);
  useEffect(() => {
    const bump = () => setGen((n) => n + 1);
    const mo = new MutationObserver(bump);
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ["dir"] });
    const el = ref.current;
    let lastW = el?.clientWidth ?? 0;
    const ro = typeof ResizeObserver !== "undefined" && el ? new ResizeObserver(() => {
      const w = el.clientWidth;
      if (Math.abs(w - lastW) > 16) { lastW = w; bump(); }
    }) : null;
    if (el && ro) ro.observe(el);
    return () => { mo.disconnect(); ro?.disconnect(); };
  }, [ref]);
  return `${base}:${gen}`;
}

export function SectionChips({ t, lang, o }: P) {
  const host = useRef<HTMLDivElement>(null);
  const mark = useLayoutMark(host);
  if (!o.dishes.length) return null;   // nothing to choose from yet
  return (
    <div ref={host} className={ui.hrow}>
      {[{ id: 0, name: null as never, count: 0 }, ...o.sections].map((s) => (
        <button key={s.id} type="button" className={`${ui.chip} ${o.section === s.id ? ui.on : ""} ${styles.slideChip}`} data-help="section"
          aria-pressed={o.section === s.id} onClick={() => o.setSection(s.id)}>
          {o.section === s.id && <SlideMark id={mark} className={styles.chipMark} />}{s.id ? word(s.name, lang) : t("all")}</button>
      ))}
    </div>
  );
}

/** List or cards: two icons in a small switch, at the end of the phone's chips and at the top of the large screens'
 *  sections (owner, 2026-12-07). The choice is kept on the device for this place (order.logic.ts: view). */
export function ViewSwitch({ o }: { t: T; o: OrderState }) {
  if (!o.dishes.length) return null;
  return <ListCards value={o.view} onChange={o.setView} />;
}

/** The phone's sections as chips, with the list / cards switch at the row's end. */
export function ChipRow(props: P) {
  return <div className={styles.chipRow}><SectionChips {...props} /><ViewSwitch t={props.t} o={props.o} /></div>;
}

export function SectionRail({ t, lang, o }: P) {
  const nav = useRef<HTMLElement>(null);
  const mark = useLayoutMark(nav);
  if (!o.dishes.length) return null;
  return (
    <nav ref={nav} className={styles.rail} aria-label={t("sections")}>
      <ViewSwitch t={t} o={o} />
      <button type="button" className={o.section === 0 ? styles.on : ""} data-help="section" onClick={() => o.setSection(0)}>
        {o.section === 0 && <SlideMark id={mark} className={styles.railMark} />}{t("all")}<em>{o.dishes.length}</em></button>
      {o.sections.map((s) => (
        <button key={s.id} type="button" className={o.section === s.id ? styles.on : ""} data-help="section" onClick={() => o.setSection(s.id)}>
          {o.section === s.id && <SlideMark id={mark} className={styles.railMark} />}{word(s.name, lang)}<em>{s.count}</em>
        </button>
      ))}
    </nav>
  );
}

/** A dish's amount, on its photo: + alone, which grows into − 2 + once it is in the order; the − and the count slide
 *  in and the pill glides to its new width, and a new count slides up over the old one (owner, 2026-12-07: nothing
 *  changes at once). Gone while the place takes no orders; a dish no longer sold keeps its − to take it out. */
function Amount({ t, o, id, name, className, quiet }: { t: T; o: OrderState; id: number; name: string; className?: string; quiet?: boolean }) {
  const reduce = useReduceMotion();
  const d = o.dishes.find((x) => x.id === id), n = o.basket[id] ?? 0;
  if (!o.place?.takesOrders || !d || (!d.available && n === 0)) return null;
  const move = { duration: (reduce ? 0 : duration.base) / 1000, ease: easing.out };
  const pop = { initial: { opacity: 0, scale: 0.6 }, animate: { opacity: 1, scale: 1 }, exit: { opacity: 0, scale: 0.6 }, transition: move };
  return (
    <m.span layout transition={move} className={`${styles.amount} ${quiet ? styles.quiet : ""} ${className ?? ""}`} onClick={(e) => e.stopPropagation()} data-help="obvious">{/* not a button: keeps a tap on − or + from opening the row */}
      <AnimatePresence initial={false} mode="popLayout">
        {n > 0 && <m.button key="less" layout="position" {...pop} type="button" className={styles.step} data-help="qty"
          aria-label={t("less_of", { name })} onClick={() => o.remove(id)}>−</m.button>}
        {n > 0 && (
          <m.span key="n" layout="position" {...pop} className={styles.count}>
            <AnimatePresence initial={false} mode="popLayout">
              <m.b key={n} initial={{ y: reduce ? 0 : 10, opacity: 0 }} animate={{ y: 0, opacity: 1 }} exit={{ y: reduce ? 0 : -10, opacity: 0 }} transition={move}>{n}</m.b>
            </AnimatePresence>
          </m.span>
        )}
      </AnimatePresence>
      <m.button layout="position" transition={move} type="button" className={styles.step} data-help="qty" disabled={!d.available}
        aria-label={t("add_dish", { name })} onClick={() => o.add(id)}>+</m.button>
    </m.span>
  );
}

/** A dish's note for the kitchen, as a small note icon just before its − and + (owner, 2026-12-07: "why waste space?";
 *  replaced: "Add note" on a line of its own under the price). It pops in once the dish is in the order and out when it
 *  leaves, and opens the note window; with a note written it is tinted orange, the note in its label and tooltip, and the
 *  order shows the words. So the customer writes "no onions" as they choose, and the order is only a last look. */
function DishNote({ t, o, id, name }: { t: T; o: OrderState; id: number; name: string }) {
  const reduce = useReduceMotion();
  const note = o.notes[id];
  const show = !!o.place?.takesOrders && (o.basket[id] ?? 0) > 0;
  const move = { duration: (reduce ? 0 : duration.base) / 1000, ease: easing.out };
  return (
    <AnimatePresence initial={false} mode="popLayout">
      {show && (
        <m.button key="note" layout="position" transition={move} initial={{ opacity: 0, scale: 0.6 }} animate={{ opacity: 1, scale: 1 }}
          exit={{ opacity: 0, scale: 0.6 }} type="button" className={`${styles.noteIcon} ${note ? styles.noteOn : ""}`} data-help="note"
          aria-label={note ? `${t("note.edit", { dish: name })}: ${note}` : t("note.edit", { dish: name })} title={note || t("note.add")}
          onClick={(e) => { e.stopPropagation(); o.openNote(id, "menu"); }}><MessageSquareText aria-hidden /></m.button>
      )}
    </AnimatePresence>
  );
}

/** Every section with its dishes (only the chosen one, when one is chosen), as rows or as cards (o.view). Tapping a
 *  dish (its photo, name or price) opens the big view (PhotoWindow); only its − and + change the amount. The big view,
 *  like a card's photos, slides through every photo, with a dot per photo. A dish with no photo shows its first letter on a plain
 *  grey tile, so it never looks like a photo that failed to load. Switching list / cards or the section slides the new
 *  dishes in. A place not taking orders shows its menu without − and +, and NotTaking says why. While it is read,
 *  placeholder rows; a menu that could not be read says so, with Try again; a place with no dishes yet says that (STRICT
 *  SCREEN RULES 23: never a blank page). */
export function MenuList({ t, lang, o }: P) {
  const reduce = useReduceMotion();
  const p = o.place!;
  if (!o.menuRead) return o.loadError ? <PageFailure text={t(o.loadError)} code={o.loadError} onRetry={() => void o.retry()} t={t} /> : <Loading t={t} count={6} />;
  if (!o.dishes.length) return <Empty icon={UtensilsCrossed} title={t("menu_empty")} line={t("menu_empty.line")} />;
  const shown = o.sections.filter((s) => !o.section || s.id === o.section);
  const slide = { duration: (reduce ? 120 : duration.base) / 1000, ease: easing.out };
  return (
    <div className={`${ui.list} ${ui.cards}`}>
      <AnimatePresence initial={false} mode="wait">
        <m.div key={`${o.view}:${o.section}`} className={styles.menuSlide} transition={slide}
          initial={{ opacity: 0, y: reduce ? 0 : 12 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: reduce ? 0 : -8 }}>
          {shown.map((s) => (
            <section key={s.id}>
              <h2 className={ui.area}>{word(s.name, lang)}</h2>
              <div className={o.view === "cards" ? styles.cardGrid : styles.dishes}>
                {o.dishes.filter((d) => d.idSection === s.id).map((d) => {
                  const name = word(d.name, lang);
                  const urls = d.photos.map((x) => o.photos[x]).filter(Boolean);
                  // only + adds (owner, 2026-12-13: "don't make it confusing"); the rest of a dish opens its photos big, and a
                  // dish without photos has nothing to open, so its name is plain text
                  const tap = { type: "button" as const, "data-help": "dish-photo", onClick: () => o.openPhotos(d.id, 0), "aria-label": t("photos.open", { name }) };
                  const letter = <span>{name.slice(0, 1)}</span>;
                  if (o.view === "cards") return (
                    // a card: its photos on top (slide, dots, tap for the big view), the amount on the photo's top corner,
                    // then the name and price
                    <div key={d.id} className={`${styles.dishCard} ${d.available ? "" : styles.off}`}>
                      <div className={`${styles.cph} ${urls.length ? "" : styles.noPhoto}`}>
                        {urls.length ? <PhotoSlides urls={urls} name={name} onOpen={(i) => o.openPhotos(d.id, i)} /> : letter}
                        <span className={styles.onCard}><DishNote t={t} o={o} id={d.id} name={name} /><Amount t={t} o={o} id={d.id} name={name} /></span>
                      </div>
                      {urls.length
                        ? <button {...tap} className={styles.ctxt}><b>{name}</b><span className={styles.price}>{money(d.price, p.currency, lang)}</span></button>
                        : <div className={styles.ctxt}><b>{name}</b><span className={styles.price}>{money(d.price, p.currency, lang)}</span></div>}
                    </div>
                  );
                  return (
                    // a compact row, as the staff Bill's list (owner, 2026-12-20: "show items smaller, scan the menu quickly"):
                    // a small photo square (tapped: the big view), the name and price under it, the note and the amount at the
                    // end; the dish's line under its name is left out, so many dishes fit on one screen
                    <div key={d.id} className={`${styles.dish} ${d.available ? "" : styles.off}`}>
                      <span className={`${styles.ph} ${urls.length ? "" : styles.noPhoto}`}>
                        {urls.length
                          // eslint-disable-next-line @next/next/no-img-element -- a photo already made small on upload
                          ? <button type="button" className={styles.phBtn} data-help="dish-photo" aria-label={t("photos.open", { name })} onClick={() => o.openPhotos(d.id, 0)}><img src={urls[0]} alt="" /></button>
                          : letter}
                      </span>
                      {(() => {
                        const text = <><b>{name}</b><span className={styles.price}>{money(d.price, p.currency, lang)}</span></>;
                        return urls.length ? <button {...tap} className={styles.dishTap}>{text}</button> : <div className={styles.dishTap}>{text}</div>;
                      })()}
                      <span className={styles.qtyGroup}><DishNote t={t} o={o} id={d.id} name={name} /><Amount t={t} o={o} id={d.id} name={name} quiet /></span>
                    </div>
                  );
                })}
              </div>
            </section>
          ))}
        </m.div>
      </AnimatePresence>
      <PhotoWindow t={t} lang={lang} o={o} />
      <NoteWindow t={t} lang={lang} o={o} from="menu" />
    </div>
  );
}

/** The order: each dish with − and +, and under it its note for the kitchen (or "Add note"), which opens the note window;
 *  the total, where it goes and how it is paid, and Place order. `withKind` (the
 *  order, on every screen of a place's page) also shows how you order above the total; the table page orders at its table. */
export function OrderCard({ t, lang, o, onPlace, withKind }: P & { onPlace: () => void; withKind?: boolean }) {
  const p = o.place!;
  return (
    <div className={styles.card}>
      <div className={ui.head}><div className={ui.sub}>{p.name} · {t(`kind.${o.kind}`)}</div><b>{t("your_order")}</b></div>
      <div className={ui.lines}>
        {o.lines.length ? o.lines.map((l) => (
          <div key={l.dish.id} className={ui.row}>
            <div className={ui.grow}>{word(l.dish.name, lang)}<div className={`${ui.sub} ${ui.amt}`}>{money(l.dish.price, p.currency, lang)}</div>
              <button type="button" className={`${styles.noteBtn} ${o.notes[l.dish.id] ? styles.noteSet : ""}`} data-help="note" dir="auto"
                aria-label={t("note.edit", { dish: word(l.dish.name, lang) })} onClick={() => o.openNote(l.dish.id, "order")}>
                {o.notes[l.dish.id] || t("note.add")}
              </button>
            </div>
            <button type="button" className={styles.qbtn} data-help="qty" aria-label={t("less")} onClick={() => o.remove(l.dish.id)}>−</button>
            <b className={styles.qn}>{l.quantity}</b>
            <button type="button" className={styles.qbtn} data-help="qty" aria-label={t("more")} onClick={() => o.add(l.dish.id)}>+</button>
          </div>
        )) : <Empty icon={ShoppingBag} title={t("order_empty")} line={t("tap_a_dish")} />}
      </div>
      {withKind && o.kinds.length > 1 && <div className={styles.sheetKind}><KindSwitch t={t} o={o} /></div>}
      <Reveal show={o.kind === "delivery" && o.signedIn}><DeliverRows t={t} lang={lang} o={o} /></Reveal>
      <div className={`${ui.tot} ${withKind && o.kinds.length > 1 && !(o.kind === "delivery" && o.signedIn) ? styles.noTop : ""}`}>
        <div className={ui.big}><span>{t("total")}</span><span className={ui.amt}>{money(o.total, p.currency, lang)}</span></div>
        <div>{whereLine({ t, lang, o })}. {t(`pay.${o.kind}`)}</div>
        <Reveal show={!!o.error || !!o.changed}><p className={ui.err} role="alert">{o.changed ? changedLine({ t, lang, o }) : o.error ? t(o.error) : ""}</p></Reveal>
      </div>
      <div className={ui.acts}>
        <Button touch variant="primary" data-help="place-order" disabled={!o.canOrder} loading={o.sending} onClick={onPlace}>{t("place_order")}</Button>
      </div>
      <NoteWindow t={t} lang={lang} o={o} from="order" />
      <DeliverWindow t={t} lang={lang} o={o} />
    </div>
  );
}

/** A delivery's phone and address, each a row that opens its window: "Choose…" in the accent until the customer taps one. */
function DeliverRows({ t, lang, o }: P) {   // <bdi>: a phone keeps its digit order but sits under its label in Arabic too
  const row = (help: string, Icon: typeof Phone, label: string, value: string | null, open: () => void) => (
    <button type="button" className={`${ui.row} ${styles.pick}`} data-help={help} onClick={open}>
      <Icon aria-hidden className={styles.pickIcon} />
      <span className={ui.grow}>{label}<span className={value ? styles.pickValue : styles.pickChoose}>{value ? <bdi>{value}</bdi> : t("deliver.choose")}</span></span>
    </button>
  );
  return (
    <div className={styles.deliver}>
      {row("pick-phone", Phone, t("deliver.phone"), o.contact?.phone ?? null, () => o.openDeliver("phone"))}
      {row("pick-address", MapPin, t("deliver.address"), o.address ? addressLine(o.address, lang) : null, () => o.openDeliver("address"))}
    </div>
  );
}

/** Choosing this delivery's phone or address (STRICT SCREEN RULES 16: in a window): the saved ones to tap, the chosen one
 *  tinted, and under them a new one to add, which this order then uses. */
function DeliverWindow({ t, lang, o }: P) {
  const shown = useLast(o.deliverWin) ?? "phone";   // keeps the closing window's look while it shrinks away
  const saved = shown === "phone" ? o.contacts.length > 0 : o.addresses.length > 0;
  return (
    <Modal open={!!o.deliverWin} onClose={o.closeDeliver} title={t(shown === "phone" ? "deliver.phone_title" : "deliver.address_title")}
      icon={shown === "phone" ? Phone : MapPin} context={t("your_order")} closeLabel={t("close")} wide={shown === "address"} help={{ of: menuWindows.windows.deliver, t }}
      footer={shown === "phone"
        ? <Button touch variant="primary" data-help="order-add-phone" loading={o.adding} onClick={() => void o.addPhone()}>{t("add_phone")}</Button>
        : <Button touch variant="primary" data-help="order-add-address" loading={o.adding} onClick={() => void o.addAddress()}>{t("add_address")}</Button>}>
      <form className={ui.form} onSubmit={(e) => { e.preventDefault(); void (shown === "phone" ? o.addPhone() : o.addAddress()); }}>
        {saved && <div className={ui.inset}>
          {shown === "phone" ? o.contacts.map((c) => (
            <button key={c.id} type="button" className={`${ui.row} ${c.id === o.contact?.id ? ui.sel : ""}`} data-help="obvious" onClick={() => o.choosePhone(c.id)}>
              <span className={ui.grow}><bdi dir="ltr">{c.phone}</bdi></span>{c.id === o.contact?.id && <span className={ui.sub}><Icon icon={Check} size={16} /></span>}
            </button>
          )) : o.addresses.map((a) => (
            <button key={a.id} type="button" className={`${ui.row} ${styles.pick} ${a.id === o.address?.id ? ui.sel : ""}`} data-help="obvious" onClick={() => o.chooseAddress(a.id)}>
              <span className={ui.grow} dir="auto">{addressLine(a, lang)}</span>{a.id === o.address?.id && <span className={ui.sub}><Icon icon={Check} size={16} /></span>}
            </button>
          ))}
        </div>}
        {saved && <p className={`${ui.sub} ${ui.flush}`}>{t("deliver.new")}</p>}
        {shown === "phone" ? <PhoneFields t={t} c={o.fresh} /> : <AddressFields t={t} lang={lang} c={o.fresh} />}
        <Reveal show={!!o.deliverError}><p className={`${ui.err} ${ui.flush}`} role="alert">{o.deliverError ? t(o.deliverError) : ""}</p></Reveal>
      </form>
    </Modal>
  );
}

/** A dish's note for the kitchen, in its own window (STRICT SCREEN RULES 16: a change is made in a window): one line of
 *  text, at most NOTE_MAX characters, with Save inside the field at its end (owner, 2026-12-07; replaced: Save in a footer
 *  band under it), so the window is one field and its hint; Enter saves too. Saved empty, the dish has no note. */
function NoteWindow({ t, lang, o, from }: P & { from: "menu" | "order" }) {
  const d = o.noteFor;
  return (
    <Modal open={!!d && o.noteFrom === from} onClose={o.closeNote} title={t("note.title")} icon={MessageSquareText}
      context={from === "menu" ? o.place?.name ?? "" : t("your_order")} closeLabel={t("close")} help={{ of: menuWindows.windows.note, t }}>
      <form className={ui.form} onSubmit={(e) => { e.preventDefault(); o.saveNote(); }}>
        <Input label={t("note.for", { dish: d ? word(d.name, lang) : "" })} touch dir="auto" value={o.noteDraft} maxLength={NOTE_MAX} autoFocus
          onChange={(e) => o.setNoteDraft(e.target.value)}
          end={<Button touch variant="primary" data-help="obvious" onClick={o.saveNote}>{t("note.save")}</Button>} />
        <p className={`${ui.sub} ${ui.flush}`}>{t("note.hint")}</p>
      </form>
    </Modal>
  );
}

/** The phone's floating bar while the order has dishes: how many, the total, View order. */
export function OrderBar({ t, lang, o, onOpen }: P & { onOpen: () => void }) {
  const show = !!o.count && !!o.place;
  const shown = useLast(show ? { count: o.count, total: o.total, currency: o.place!.currency, kind: o.kind } : null);
  useEffect(() => {
    if (!show) return;
    document.documentElement.style.setProperty("--toast-bottom", "156px");
    return () => { document.documentElement.style.removeProperty("--toast-bottom"); };
  }, [show]);
  return (
    <Reveal show={show}>
      {shown && (
        <div className={styles.pbar} data-help="view-order" onClick={onOpen}>
          <span className={styles.pcount}>{shown.count}</span>
          <span className={ui.grow}><b className={ui.amt}>{money(shown.total, shown.currency, lang)}</b><span className={ui.sub}>{t(`kind.${shown.kind}`)}</span></span>
          <Button variant="primary" data-help="view-order" onClick={(e) => { e.stopPropagation(); onOpen(); }}>{t("view_order")}</Button>
        </div>
      )}
    </Reveal>
  );
}

/** The big view of a dish's photos (STRICT SCREEN RULES 16: in the shared window, which opens and closes with its own
 *  light): the dish's name and the place, the photos to slide, and in the footer its price with − and + (Amount), so a
 *  customer who likes what they see adds it there. Keeps the closing dish's photos while the window shrinks away. */
function PhotoWindow({ t, lang, o }: P) {
  const touch = useLayoutClass() !== "desktop";
  const last = useRef<{ id: number; index: number } | null>(null);
  if (o.viewer) last.current = o.viewer;
  const v = o.viewer ?? last.current;
  const d = v ? o.dishes.find((x) => x.id === v.id) : undefined;
  const p = o.place;
  if (!d || !p) return null;
  const name = word(d.name, lang);
  const urls = d.photos.map((x) => o.photos[x]).filter(Boolean);
  return (
    <Modal open={!!o.viewer} onClose={o.closePhotos} title={name} icon={Images} context={p.name} closeLabel={t("close")} help={{ of: menuWindows.windows.photos, t }}
      footer={<div className={styles.bigFoot}><span className={styles.price}>{money(d.price, p.currency, lang)}</span><Amount t={t} o={o} id={d.id} name={name} /></div>}>
      <PhotoSlides key={`${v!.id}:${v!.index}`} urls={urls} start={v!.index} name={name} big touch={touch} />
    </Modal>
  );
}
