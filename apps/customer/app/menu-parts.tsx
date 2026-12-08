// apps/customer/app/menu-parts.tsx — a place's menu and the order being built, drawn the same on the place's page and
// the table page's Menu tab, exactly as the Fresh layout draws them (parked/apple-design/customer.html): the place's band
// (large screens), how you order and where it goes, the sections (chips on the phone, a list on the side on large
// screens), the list / cards switch, each dish (a row: name, the line under it, price, photo with +; or a card: the photo
// on top, name and price), the order card with each dish's note for the kitchen
// and its window, a delivery's phone and address (chosen by the customer in their windows, never picked for them), the
// phone's floating bar.
// Props in, callbacks out; no data access. Their words: the app dictionary app/i18n/ (withMenu); their help: menuHelp (menu-help.ts).
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Choice } from "@fasolya/ui/components/Choice";
import { Button } from "./ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { Modal } from "@fasolya/ui/components/Modal";
import { Input } from "@fasolya/ui/components/Input";
import type { Language } from "@fasolya/ui/i18n";
import type { OrderType } from "@fasolya/services/customer";
import type { OrderState } from "./order.logic.ts";
import { money, word } from "./format.ts";
import { Empty, Loading, Logo, PageFailure } from "./ui.tsx";
import { LayoutGrid, List, MapPin, MessageSquareText, Phone, ShoppingBag, UtensilsCrossed } from "lucide-react";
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

export function KindSwitch({ t, o }: { t: T; o: OrderState }) {
  if (o.kinds.length < 2) return null;
  return <Choice label={t("how")} hideLabel fill segmented value={o.kind} onPick={(k) => o.setKind(k as OrderType)} data-help="kind"
    options={o.kinds.map((k) => ({ id: k, label: t(`kind.${k}`) }))} />;
}

/** Under the place's name, or the table page's tabs, while the place takes no orders from the app: why its dishes have no +. */
export function NotTaking({ t, o }: { t: T; o: OrderState }) {
  return o.place && !o.place.takesOrders ? <p className={styles.closed}>{t("not_taking", { name: o.place.name })}</p> : null;
}

/** Large screens: the place's band over the menu: its logo and name (the pin star after it), what it is, how you order. */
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
        <div className={styles.how}><KindSwitch t={t} o={o} /><span className={styles.where}>{whereLine({ t, lang, o })}</span></div>
      </div>
      <NotTaking t={t} o={o} />
    </>
  );
}

export function SectionChips({ t, lang, o }: P) {
  if (!o.dishes.length) return null;   // nothing to choose from yet
  return (
    <>
      {[{ id: 0, name: null as never, count: 0 }, ...o.sections].map((s) => (
        <button key={s.id} type="button" className={`${ui.chip} ${o.section === s.id ? ui.on : ""}`} data-help="section"
          aria-pressed={o.section === s.id} onClick={() => o.setSection(s.id)}>{s.id ? word(s.name, lang) : t("all")}</button>
      ))}
    </>
  );
}

/** List or cards: two icons in a small switch, at the end of the phone's chips and at the top of the large screens'
 *  sections (owner, 2026-12-07). The choice is kept on the device for this place (order.logic.ts: view). */
export function ViewSwitch({ t, o }: { t: T; o: OrderState }) {
  if (!o.dishes.length) return null;
  return (
    <div role="radiogroup" aria-label={t("view")} className={styles.vsw}>
      {([["rows", List], ["cards", LayoutGrid]] as const).map(([v, Icon]) => (
        <button key={v} type="button" role="radio" aria-checked={o.view === v} aria-label={t(`view.${v}`)} title={t(`view.${v}`)}
          className={o.view === v ? styles.on : ""} data-help="menu-view" onClick={() => o.setView(v)}><Icon aria-hidden /></button>
      ))}
    </div>
  );
}

/** The phone's sections as chips, with the list / cards switch at the row's end. */
export function ChipRow(props: P) {
  return <div className={styles.chipRow}><div className={ui.hrow}><SectionChips {...props} /></div><ViewSwitch t={props.t} o={props.o} /></div>;
}

export function SectionRail({ t, lang, o }: P) {
  if (!o.dishes.length) return null;
  return (
    <nav className={styles.rail} aria-label={t("sections")}>
      <ViewSwitch t={t} o={o} />
      <button type="button" className={o.section === 0 ? styles.on : ""} data-help="section" onClick={() => o.setSection(0)}>{t("all")}<em>{o.dishes.length}</em></button>
      {o.sections.map((s) => (
        <button key={s.id} type="button" className={o.section === s.id ? styles.on : ""} data-help="section" onClick={() => o.setSection(s.id)}>
          {word(s.name, lang)}<em>{s.count}</em>
        </button>
      ))}
    </nav>
  );
}

/** Every section with its dishes (only the chosen one, when one is chosen). A tap on a dish adds one; the count shows on
 *  its photo. A dish with no photo shows its first letter on a plain grey tile, so it never looks like a photo that
 *  failed to load. A place not taking orders shows its menu without the +, and
 *  NotTaking says why. While it is read, placeholder rows; a menu that could not be read says so, with Try again; a place with
 *  no dishes yet says that (STRICT SCREEN RULES 23: never a blank page). */
export function MenuList({ t, lang, o }: P) {
  const p = o.place!;
  if (!o.menuRead) return o.loadError ? <PageFailure text={t(o.loadError)} onRetry={() => void o.retry()} t={t} /> : <Loading t={t} count={6} />;
  if (!o.dishes.length) return <Empty icon={UtensilsCrossed} title={t("menu_empty")} line={t("menu_empty.line")} />;
  const shown = o.sections.filter((s) => !o.section || s.id === o.section);
  return (
    <div className={`${ui.list} ${ui.cards}`}>
      {shown.map((s) => (
        <section key={s.id}>
          <h2 className={ui.area}>{word(s.name, lang)}</h2>
          <div className={o.view === "cards" ? styles.cardGrid : styles.dishes}>
            {o.dishes.filter((d) => d.idSection === s.id).map((d) => {
              const n = o.basket[d.id] ?? 0;
              const photo = d.photos[0] ? o.photos[d.photos[0]] : undefined;
              const name = word(d.name, lang);
              const pic = (cls: string) => (
                <span className={`${cls} ${photo ? "" : styles.noPhoto}`}>
                  {/* eslint-disable-next-line @next/next/no-img-element -- a photo already made small on upload */}
                  {photo ? <img src={photo} alt="" /> : name.slice(0, 1)}
                  {n > 0 ? <span className={styles.inc}>{n}</span> : p.takesOrders && d.available ? <span className={styles.add}>+</span> : null}
                </span>
              );
              const tap = { type: "button" as const, "data-help": "dish", disabled: !d.available,
                onClick: () => (p.takesOrders ? o.add(d.id) : undefined), "aria-label": t("add_dish", { name }) };
              // a card: the photo on top, then the name and price; the line under the name stays in the list view
              return o.view === "cards"
                ? <button key={d.id} {...tap} className={styles.dishCard}>{pic(styles.cph)}<span className={styles.ctxt}><b>{name}</b><span className={styles.price}>{money(d.price, p.currency, lang)}</span></span></button>
                : (
                <button key={d.id} {...tap} className={styles.dish}>
                  <span className={ui.grow}>
                    <b>{name}</b>
                    {d.description && <span className={styles.desc}>{word(d.description, lang)}</span>}
                    <span className={styles.price}>{money(d.price, p.currency, lang)}</span>
                  </span>
                  {pic(styles.ph)}
                </button>
              );
            })}
          </div>
        </section>
      ))}
    </div>
  );
}

/** The order: each dish with − and +, and under it its note for the kitchen (or "Add note"), which opens the note window;
 *  the total, where it goes and how it is paid, and Place order. `withKind` (the phone's
 *  order sheet) also shows how you order above the total, so the customer can switch to Delivery without going back; on
 *  larger screens the switch already sits beside the menu, in view. */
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
                aria-label={t("note.edit", { dish: word(l.dish.name, lang) })} onClick={() => o.openNote(l.dish.id)}>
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
        <Reveal show={!!o.error}><p className={ui.err} role="alert">{o.error ? t(o.error) : ""}</p></Reveal>
      </div>
      <div className={ui.acts}>
        <Button touch variant="primary" data-help="place-order" disabled={!o.canOrder} loading={o.sending} onClick={onPlace}>{t("place_order")}</Button>
      </div>
      <NoteWindow t={t} lang={lang} o={o} />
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
  const shown = o.deliverWin ?? "phone";   // keeps the closing window's look while it shrinks away
  const saved = shown === "phone" ? o.contacts.length > 0 : o.addresses.length > 0;
  return (
    <Modal open={!!o.deliverWin} onClose={o.closeDeliver} title={t(shown === "phone" ? "deliver.phone_title" : "deliver.address_title")}
      icon={shown === "phone" ? Phone : MapPin} context={t("your_order")} closeLabel={t("close")} wide={shown === "address"}
      footer={<Button touch variant="primary" data-help={shown === "phone" ? "order-add-phone" : "order-add-address"} loading={o.adding}
        onClick={() => void (shown === "phone" ? o.addPhone() : o.addAddress())}>{t(shown === "phone" ? "add_phone" : "add_address")}</Button>}>
      <form className={ui.form} onSubmit={(e) => { e.preventDefault(); void (shown === "phone" ? o.addPhone() : o.addAddress()); }}>
        {saved && <div className={ui.inset}>
          {shown === "phone" ? o.contacts.map((c) => (
            <button key={c.id} type="button" className={`${ui.row} ${c.id === o.contact?.id ? ui.sel : ""}`} data-help="choose-phone" onClick={() => o.choosePhone(c.id)}>
              <span className={ui.grow} dir="ltr">{c.phone}</span>{c.id === o.contact?.id && <span className={ui.sub}>✓</span>}
            </button>
          )) : o.addresses.map((a) => (
            <button key={a.id} type="button" className={`${ui.row} ${styles.pick} ${a.id === o.address?.id ? ui.sel : ""}`} data-help="choose-address" onClick={() => o.chooseAddress(a.id)}>
              <span className={ui.grow} dir="auto">{addressLine(a, lang)}</span>{a.id === o.address?.id && <span className={ui.sub}>✓</span>}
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
 *  text, at most NOTE_MAX characters, and Save; saved empty, the dish has no note. */
function NoteWindow({ t, lang, o }: P) {
  const d = o.noteFor;
  return (
    <Modal open={!!d} onClose={o.closeNote} title={t("note.title")} icon={MessageSquareText} context={t("your_order")} closeLabel={t("close")}
      footer={<Button touch variant="primary" data-help="save-note" onClick={o.saveNote}>{t("note.save")}</Button>}>
      <form className={ui.form} onSubmit={(e) => { e.preventDefault(); o.saveNote(); }}>
        <Input label={t("note.for", { dish: d ? word(d.name, lang) : "" })} touch dir="auto" value={o.noteDraft} maxLength={NOTE_MAX} autoFocus
          onChange={(e) => o.setNoteDraft(e.target.value)} />
        <p className={`${ui.sub} ${ui.flush}`}>{t("note.hint")}</p>
      </form>
    </Modal>
  );
}

/** The phone's floating bar while the order has dishes: how many, the total, View order. */
export function OrderBar({ t, lang, o, onOpen }: P & { onOpen: () => void }) {
  if (!o.count || !o.place) return null;
  return (
    <div className={styles.pbar} data-help="view-order" onClick={onOpen}>
      <span className={styles.pcount}>{o.count}</span>
      <span className={ui.grow}><b className={ui.amt}>{money(o.total, o.place.currency, lang)}</b><span className={ui.sub}>{t(`kind.${o.kind}`)}</span></span>
      <Button variant="primary" data-help="view-order" onClick={(e) => { e.stopPropagation(); onOpen(); }}>{t("view_order")}</Button>
    </div>
  );
}
