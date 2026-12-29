// apps/staff/app/(shared)/menu/menu.sections.tsx — the Menu page's parts, as designed in parked/apple-design/studio.html
// (owner, 2026-11-27); each view arranges them: the search, Sections and + Product at the end of the top bar; the sections
// as chips (All, then each; the chosen one can be renamed); the products as the shared Table (large screen: Product,
// Section, Kind, Price, Kitchen cost, In stock, Off; 50 at a time, sorted by the heading tapped) or a list (tablet, phone);
// the chosen product in the detail column (its photos, its name in each language, its money, On sale, Remove, Change
// price, Edit); and the windows (the product, a section, removing, adding a photo, one photo, the menu's QR code). Props in, callbacks out; no data access.
import { AnimatePresence, m } from "motion/react";
import { ImageOff, ImagePlus, ChefHat, ChevronDown, ChevronLeft, ChevronRight, Package, Plus, TriangleAlert, Trash2, UtensilsCrossed, FolderPlus, FolderCog, Languages, Copy, Download, MessageSquareText, X, QrCode as QrIcon } from "lucide-react";
import { useState } from "react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { QrCode } from "@fasolya/ui/components/QrCode";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatMoney, formatNumber, groupAmount, isolate, LANGUAGES, ungroupAmount, type Language } from "@fasolya/ui/i18n";
import { UNITS, type SaleReason } from "@fasolya/services/menu";
import type { LocalText } from "@fasolya/services/text";
import { errorKey, type MenuState } from "./menu.logic.ts";
import styles from "./menu.module.css";
import { PhotoEditor } from "@fasolya/ui/components/PhotoEditor";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { useViewOnly } from "@fasolya/ui/view-only";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: MenuState; touch: boolean };

const money = (s: MenuState, language: Language, n: number) => formatMoney(n, s.currency.code, language);
const qty = (n: number, language: Language) => formatNumber(n, language, Number.isInteger(n) ? 0 : 3);

/** The search, Sections and + Product, small, at the end of the top bar (large screen, tablet); the phone has the search
 *  above its list and the two buttons in its row. */
export function TopTools({ t, s, search = true, add = true, touch = false }: Pick<P, "t" | "s"> & { search?: boolean; add?: boolean; touch?: boolean }) {
  return (
    <>
      {search && <SearchField t={t} s={s} />}
      <MenuQrButton t={t} s={s} touch={touch} />
      <Button touch={touch} className={touch ? undefined : styles.small} data-help="menu-notes" onClick={(e) => s.openNotes(e.currentTarget.getBoundingClientRect())}>
        <Icon icon={MessageSquareText} size={touch ? 18 : 14} />{t("notes.button")}</Button>
      <Button touch={touch} className={touch ? undefined : styles.small} data-help="sections-manage" onClick={(e) => s.openSections(e.currentTarget.getBoundingClientRect())}>
        <Icon icon={FolderCog} size={touch ? 18 : 14} />{t("sections.button")}</Button>
      {add && <AddProduct t={t} s={s} touch={touch} />}
    </>
  );
}

/** The menu's QR code, small in the top bar on every screen: any staff member shows it to a customer, or opens it to save
 *  it for printing (owner, 2026-12-11). It changes nothing, so it stays usable in a hybrid business's view-only cloud copy. */
export function MenuQrButton({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button touch={touch} className={touch ? undefined : styles.small} viewOnlyOk data-help="menu-qr" disabled={!s.menuLink}
    onClick={(e) => s.openQr(e.currentTarget.getBoundingClientRect())}><Icon icon={QrIcon} size={touch ? 18 : 14} />{t("qr.button")}</Button>;
}

/** + Product: small in the top bar, or under the thumb in the phone's action bar. */
export function AddProduct({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="product-add" disabled={s.sections.length === 0} onClick={s.newProduct}>
    <Icon icon={Plus} size={touch ? 18 : 14} />{t("product.add")}</Button>;
}

/** The search over every section: Apple's grey field. */
export function SearchField({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return (
    <SharedSearch label={t("search")} value={s.query} onChange={s.setQuery} width={180} wide={wide} />
  );
}

/** The sections as chips under the top bar: All, then each; the chosen one orange. They are added, renamed and removed in
 *  the Sections window (owner, 2026-12-13: the pencil beside the chosen chip was found by nobody). */
export function SectionChips({ t, s }: Pick<P, "t" | "s">) {
  const on = s.query.trim() ? -1 : s.section?.id ?? null;
  return (
    <div className={styles.chips}>
      <button type="button" className={styles.chip} aria-pressed={on === null} data-help="section-pick" onClick={() => s.pickSection(null)}>{t("all")}</button>
      {s.sections.map((x) => (
        <button key={x.id} type="button" className={styles.chip} aria-pressed={on === x.id} data-help="section-pick" onClick={() => s.pickSection(x.id)}>
          {isolate(s.name(x.name))}</button>
      ))}
      <div className={styles.saleFilter}><SaleFilter t={t} s={s} /></div>
    </div>
  );
}

/** All, On sale, Not on sale: the database filters and counts (list_menu_products' p_on_sale; owner, 2026-12-13). */
function SaleFilter({ t, s }: Pick<P, "t" | "s">) {
  const tiles = (["all", "on", "off"] as const).map((f) => ({ id: f, label: t(`sale.${f}`) }));
  return <TileStrip label={t("sale.label")} data-help="sale-filter" tiles={tiles} selected={s.sale} onPick={(id) => s.setSale(id as typeof s.sale)} />;
}

/** Why a product cannot be sold, one reason a line ("• No kitchen cost"); never the owner's own Active switch, which has its
 *  own "Off" badge. Nothing when there is no reason. */
function Reasons({ t, reasons }: { t: T; reasons: SaleReason[] }) {
  if (reasons.length === 0) return null;
  return <ul className={styles.reasons}>{reasons.map((r) => <li key={r}>{t(`why.${r}`)}</li>)}</ul>;
}

/** The product window's title: "New product", or the open product's name. */
export const editorTitle = (t: T, s: MenuState) => (s.editing === "new" ? t("product.new") : s.current ? s.name(s.current.name) : t("editor.title"));

/** The table's columns; the kitchen cost sorts only for a login that may see it (COST READ RULE). */
const columns = (t: T, s: MenuState): Column[] => [
  { id: "name", label: t("col.product"), sortable: true }, { id: "section", label: t("col.section"), sortable: true },
  { id: "kind", label: t("col.kind"), sortable: true }, { id: "price", label: t("col.price"), end: true, sortable: true },
  { id: "cost", label: t("col.cost"), end: true, sortable: s.costsSeen }, { id: "stock", label: t("col.stock"), end: true, sortable: true },
  { id: "state", label: t("col.why") }];

function Problem({ t, s, touch }: Omit<P, "language">) {
  const err = s.loadError ?? s.pageError;
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(err ?? "")}</p>
    {retryHelps(err) && <Button touch={touch} data-help="obvious" onClick={() => { if (s.loadError) s.retry(); s.retryPage(); }}>{t("retry")}</Button>}</div>;
}
function Empty({ t, s }: Pick<P, "t" | "s">) {
  return <div className={styles.empty}><Icon icon={UtensilsCrossed} /><p>{t(s.query.trim() ? "empty.search" : s.sections.length ? "empty.section" : "empty.menu")}</p></div>;
}

/** The large screen: every product of the chosen section (or all) in the shared Table, as designed. */
export function MenuTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError || s.pageError) return <Problem t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.tableLoading && s.products.length === 0 && <Empty t={t} s={s} />}>
      {s.tableLoading && [0, 1, 2, 3].map((i) => <tr key={i}><td colSpan={7}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.products.map((p) => (
        <tr key={p.id} className={p.onSale ? "" : styles.off} data-help="product-pick" aria-selected={s.shown?.id === p.id} tabIndex={0}
          onClick={() => s.pick(p.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(p.id); } }}>
          <td><b className={styles.cellName}>{isolate(s.name(p.name))}</b></td>
          <td className={styles.subCell}>{isolate(s.name(p.section))}</td>
          <td>{t(p.isPrepared ? "kind.made" : "kind.bought")}</td>
          <td className={`numeric ${styles.r}`}>{p.price === null ? <span className={styles.noPrice}>{t("no_price")}</span> : money(s, language, p.price)}</td>
          <td className={`numeric ${styles.r}`}>{p.cost === null ? "—" : money(s, language, p.cost)}</td>
          <td className={`numeric ${styles.r}`}>{p.isPrepared ? "—" : qty(p.stock, language)}</td>
          <td>{!p.isActive && <span className={styles.badgeOff}>{t("off")}</span>}<Reasons t={t} reasons={p.reasons} /></td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same products as one rounded list, with the sort above it and "50 of 120". */
export function MenuList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError || s.pageError) return <Problem t={t} s={s} touch />;
  if (!s.tableLoading && s.products.length === 0) return <Empty t={t} s={s} />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.tableLoading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.products.map((p, i) => (
            <ListRow key={p.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.shown?.id === p.id ? styles.sel : ""} ${p.onSale ? "" : styles.off}`}
                data-help="product-pick" aria-pressed={chosen ? s.shown?.id === p.id : undefined} onClick={() => s.pick(p.id)}>
                <span className={styles.rowText}><span className={styles.cellName}>{isolate(s.name(p.name))}</span>
                  <span className={styles.subCell}>{isolate(s.name(p.section))} · {t(p.isPrepared ? "kind.made" : "kind.bought")}</span>
                  <Reasons t={t} reasons={p.reasons} /></span>
                {!p.isActive && <span className={styles.badgeOff}>{t("off")}</span>}
                <span className={`numeric ${styles.rowPrice}`}>{p.price === null ? t("no_price") : money(s, language, p.price)}</span>
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many products are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span></div>;
}

/** The chosen product in the detail column (on the phone, its own screen with Back): its section, kind and unit, its name
 *  and price; its name in each language; its money (price, and the kitchen cost or what is in stock); On sale; Remove and
 *  Edit (the product window, the price included). */
export function ProductDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const p = s.shown;
  if (!p) return <aside className={styles.detail}>{!s.tableLoading && <div className={styles.empty}><Icon icon={UtensilsCrossed} /><p>{t("detail.none")}</p></div>}</aside>;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{isolate(s.name(p.section))} · {t(p.isPrepared ? "kind.made" : "kind.bought")} · {t(`unit.${p.unit}`)}</span>
        <b className={styles.headTitle}>{isolate(s.name(p.name))}</b>
        <span className={`numeric ${styles.headLine}`}>{p.price === null ? t("no_price") : money(s, language, p.price)}</span>
      </div>
      <div className={styles.lines}>
        <PhotoStrip t={t} s={s} touch={touch} />
        <div className={styles.sec}>{t("names")}</div>
        {(Object.keys(LANGUAGES) as Language[]).map((l) => (
          // the row keeps the page's direction (label first); only the name is written in its own language's direction
          <div key={l} className={styles.row}><span>{LANGUAGES[l].name}</span><span className={styles.value} dir={LANGUAGES[l].dir}>{p.name[l]?.trim() || "—"}</span></div>
        ))}
        <div className={styles.sec}>{t("money")}</div>
        <div className={styles.row}>{t("col.price")}<span className="numeric">{p.price === null ? t("no_price") : money(s, language, p.price)}</span></div>
        {p.isPrepared
          ? <div className={styles.row}>{t("col.cost")}<span className="numeric">{p.cost === null ? "—" : money(s, language, p.cost)}</span></div>
          : <div className={styles.row}>{t("col.stock")}<span className="numeric">{qty(p.stock, language)}</span></div>}
        <div className={styles.row}>{t("on_sale")}
          <Switch on={p.isActive} label={t(p.isActive ? "sold_now" : "sold_out")} hideLabel touch={touch} disabled={s.switching.has(p.id)}
            data-help="product-active" onChange={() => void s.toggleActive(p)} /></div>
        {p.reasons.length > 0 && <><div className={styles.sec}>{t("why.title")}</div><div className={styles.whyBox}><Reasons t={t} reasons={p.reasons} /></div></>}
      </div>
      <div className={styles.acts}>
        <Button variant="quietDanger" touch={touch} data-help="product-remove" onClick={(e) => s.askRemove("product", p.id, e.currentTarget.getBoundingClientRect())}>
          {t("remove")}</Button>
        <Button variant="primary" touch={touch} data-help="product-edit" onClick={() => s.openProduct(p)}>{t("edit")}</Button>
      </div>
    </aside>
  );
}

/** The product's photos, the main one first, and + Photo while it has fewer than 3. */
function PhotoStrip({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  const ph = s.photos;
  return (
    <>
      <div className={styles.sec}>{t("photos")}</div>
      <div className={styles.photos}>
        {ph.loadError
          ? <Button touch={touch} className={touch ? undefined : styles.small} data-help="obvious" onClick={ph.retry}>{t("retry")}</Button>
          : ph.photos === null
            ? <Skeleton width={64} height={64} radius={10} />
            : <>
              {ph.photos.map((p) => (
                <button key={p.id} type="button" className={styles.ph} data-help="photo-open" aria-label={t("photo.open")}
                  onClick={(e) => ph.view(p, e.currentTarget.getBoundingClientRect())}>
                  {p.lost ? <span className={styles.phLost}><Icon icon={ImageOff} size={18} /><span>{t("photo.lost")}</span></span>
                    : <img src={p.url} alt="" loading="lazy" />}
                  {p.isMain && <span className={styles.phMain}>{t("photo.main")}</span>}</button>
              ))}
              <button type="button" className={`${styles.ph} ${styles.phAdd}`} data-help="photo-add" disabled={ph.full}
                title={ph.full ? t("photo.full") : undefined} onClick={(e) => ph.openAdd(e.currentTarget.getBoundingClientRect())}>
                <Icon icon={Plus} size={18} /><span>{t("photo.add")}</span></button>
            </>}
      </div>
    </>
  );
}

/** Adding a photo: one picked from this device, then turned, cropped and coloured in the editor before it is saved
 *  (ADD AND CHANGE IN A WINDOW; the shared PhotoEditor). */
export function AddPhotoWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const ph = s.photos;
  const a = ph.adding;
  const shown = useLast(a);
  return (
    <Modal help={null} open={a !== null} onClose={ph.closeAdd} icon={ImagePlus} closeLabel={t("close")} origin={a?.from} context={t("title")}
      title={t("photo.add_title", { name: shown ? isolate(shown.productName) : "" })} wide
      footer={<div className={styles.actions}><Button variant="primary" touch={touch} loading={ph.busy} disabled={!a?.file}
        data-help="photo-save" onClick={() => void ph.saveAdd()}>{t("photo.save")}</Button></div>}>
      <div className={styles.form}>
        {a?.preview && a.size
          ? <PhotoEditor src={a.preview} w={a.size.w} h={a.size.h} edit={a.edit} onEdit={ph.editPhoto} touch={touch}
              onPick={(f) => void ph.pickFile(f)} />
          : <>
              <p className={styles.hint}>{t("photo.add_hint")}</p>
              <label className={`${styles.phBig} ${styles.phPick}`}>
                <Icon icon={ImagePlus} /><span>{t("photo.choose")}</span>
                <input type="file" accept="image/*" data-help="photo-choose" aria-label={t("photo.choose")} onChange={(e) => void ph.pickFile(e.target.files?.[0] ?? null)} />
              </label>
            </>}
        <Reveal show={!!ph.problem} gap={16}>
          <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{ph.problem ? t(errorKey(ph.problem)) : ""}</p>
        </Reveal>
      </div>
    </Modal>
  );
}

/** One photo, larger, with Remove (red: it cannot be undone). */
export function PhotoWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const ph = s.photos;
  const v = ph.viewing;
  const shown = useLast(v);
  return (
    <Modal help={null} open={v !== null} onClose={ph.closeView} icon={ImagePlus} closeLabel={t("close")} origin={v?.from} context={t("title")}
      title={t("photo.title", { name: shown ? isolate(shown.productName) : "" })}
      footer={<div className={styles.actions}><Button variant="danger" touch={touch} loading={ph.busy} data-help="photo-remove"
        onClick={() => void ph.remove()}><Icon icon={Trash2} />{t("photo.remove")}</Button></div>}>
      <div className={styles.form}>
        <div className={styles.phBig}>{shown && (shown.photo.lost
          ? <span className={styles.phLost}><Icon icon={ImageOff} /><span>{t("photo.lost")}</span></span> : <img src={shown.photo.url} alt="" />)}</div>
        <p className={styles.hint}>{t(shown?.photo.lost ? "photo.lost_hint" : shown?.photo.isMain ? "photo.main_hint" : "photo.other_hint")}</p>
        <Reveal show={!!ph.problem} gap={16}>
          <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{ph.problem ? t(errorKey(ph.problem)) : ""}</p>
        </Reveal>
      </div>
    </Modal>
  );
}

/** A name (or the description) in the person's own language first; the other three open under it when asked (each is optional: a language
 *  left empty shows another filled one). */
function NameFields({ t, language, value, onChange, touch, description = false }: { t: T; language: Language; value: LocalText;
  touch: boolean; onChange: (lang: keyof LocalText, v: string) => void; description?: boolean }) {
  const [more, setMore] = useState(false);
  const others = (Object.keys(LANGUAGES) as Language[]).filter((l) => l !== language);
  const toggle = (label: string) => <><Icon icon={Languages} size={18} />{t(label)}
    <m.span className={styles.chev} animate={{ rotate: more ? 180 : 0 }}><Icon icon={ChevronDown} size={18} /></m.span></>;
  return (
    <div className={styles.names}>
      <Input label={t(description ? "field.description" : "field.name")} touch={touch} value={value[language] ?? ""} maxLength={120} onChange={(e) => onChange(language, e.target.value)} />
      {description
        ? <button type="button" className={styles.more} aria-expanded={more} data-help="description-languages" onClick={() => setMore((v) => !v)}>{toggle("field.description_languages")}</button>
        : <button type="button" className={styles.more} aria-expanded={more} data-help="name-languages" onClick={() => setMore((v) => !v)}>{toggle("field.other_languages")}</button>}
      <Reveal show={more}>
        <div className={styles.otherNames}>
          {others.map((l) => (
            <Input key={l} label={LANGUAGES[l].name} touch={touch} dir={LANGUAGES[l].dir} lang={l} value={value[l] ?? ""} maxLength={120}
              onChange={(e) => onChange(l, e.target.value)} />
          ))}
        </div>
      </Reveal>
    </div>
  );
}

/** The product form: name, description, section, kind (kitchen or stock), unit, barcode (stock only), price, cost (kitchen only), sold now. */
/** A product being added (not yet saved): always made by the business. */
const editingNew = (s: P["s"]) => s.current === null;

export function ProductFields({ t, language, s, touch }: P) {
  const f = s.form;
  const locked = s.current?.locked ?? false;
  const code = s.currency.code;
  return (
    <div className={styles.form}>
      <NameFields t={t} language={language} value={f.name} touch={touch} onChange={s.setName} />
      {/* the line under the dish's name in the customer app's menu */}
      <NameFields t={t} language={language} value={f.description} touch={touch} onChange={s.setDescription} description />
      <Select label={t("field.section")} touch={touch} value={f.idMenu ?? ""} placeholder={t("field.choose")}
        onChange={(e) => s.setField("idMenu", Number(e.target.value))}
        options={s.sections.map((x) => ({ value: String(x.id), label: s.name(x.name) }))} />
      {/* made here or bought: never chosen here (MENU MAKES PREPARED RULE, 0357); a new product is made here, a bought one
          comes in on a supplier's paper, so the window only says which it is */}
      <p className={styles.hint}>{t(editingNew(s) || f.isPrepared ? "kind.kitchen_hint" : "kind.stock_hint")}</p>
      <Select label={t("field.unit")} touch={touch} value={f.unit} disabled={locked} onChange={(e) => s.setField("unit", e.target.value as typeof f.unit)}
        options={UNITS.map((u) => ({ value: u, label: t(`unit.${u}`) }))} />
      {/* the code on a bought product's box, saved from a supplier's paper or here; corrected or cleared here only */}
      <Reveal show={!f.isPrepared}>
        <Input label={t("field.barcode")} touch={touch} dir="ltr" value={f.barcode} onChange={(e) => s.setField("barcode", e.target.value)} />
      </Reveal>
      <div className={styles.pair}>
        <Input label={t("field.price", { code })} touch={touch} inputMode="decimal" dir="ltr" value={groupAmount(f.price)}
          onChange={(e) => s.setField("price", ungroupAmount(e.target.value))} />
        <Reveal show={f.isPrepared}>
          <Input label={t("field.cost", { code })} touch={touch} inputMode="decimal" dir="ltr" value={groupAmount(f.cost)}
            onChange={(e) => s.setField("cost", ungroupAmount(e.target.value))} />
        </Reveal>
      </div>
      <p className={styles.hint}>{t(f.price.trim() ? "price.hint" : "price.none")}</p>
      <Switch on={f.isActive} label={t("sold_now")} touch={touch} className={styles.soldNow} data-help="product-active"
        onChange={(on) => s.setField("isActive", on)} />
      <Reveal show={!!s.problem} gap={16}>
        <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p>
      </Reveal>
    </div>
  );
}

/** Save, and Remove for a product that exists: under the form, always in view. */
export function ProductActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const id = s.current?.id;
  return (
    <div className={styles.actions}>
      {/* Remove appears once the product exists (after its first Save): it fades and grows in, never pops */}
      <AnimatePresence initial={false}>
        {id !== undefined && (
          <m.span key="remove" initial={{ opacity: 0, scale: 0.9 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.9 }}>
            <Button variant="quietDanger" touch={touch} data-help="product-remove" disabled={s.busy}
              onClick={(e) => s.askRemove("product", id, e.currentTarget.getBoundingClientRect())}><Icon icon={Trash2} />{t("remove")}</Button>
          </m.span>
        )}
      </AnimatePresence>
      <Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.save()}>
        {t(s.editing === "new" ? "product.create" : "save")}
      </Button>
    </div>
  );
}

/** The product window (ADD AND CHANGE IN A WINDOW): adding or changing a product happens here on every screen, so the
 *  page keeps the products in view; a sheet from the bottom on a phone, with Save under the thumb. */
export function ProductWindow({ t, language, s, touch }: P) {
  return (
    <Modal help={null} open={s.editing !== null} onClose={s.closeProduct} title={editorTitle(t, s)} icon={s.form.isPrepared ? ChefHat : Package}
      context={t("title")} closeLabel={t("close")} footer={<ProductActions t={t} s={s} touch={touch} />}>
      <ProductFields t={t} language={language} s={s} touch={touch} />
    </Modal>
  );
}

/** A section's name: adding one, or renaming the open one, with Remove for a section that holds no product. */
export function SectionModal({ t, language, s, touch }: P) {
  const f = s.sectionForm;
  const shown = useLast(f);
  const existing = shown?.id != null ? s.sections.find((x) => x.id === shown.id) ?? null : null;
  return (
    <Modal help={null} open={f !== null} onClose={s.closeSection} title={t(existing ? "section.edit" : "section.add")} icon={FolderPlus}
      context={t("sections.title")} closeLabel={t("close")} origin={f?.from} back={{ label: t("back"), onBack: s.closeSection }}
      footer={<div className={styles.actions}>
        {existing && (
          <Button variant="quietDanger" touch={touch} data-help="section-remove" disabled={s.busy || existing.count > 0}
            onClick={(e) => s.askRemove("section", existing.id, e.currentTarget.getBoundingClientRect())}><Icon icon={Trash2} />{t("remove")}</Button>
        )}
        <Button variant="primary" touch={touch} loading={s.busy} data-help="section-save" onClick={() => void s.saveSection()}>
          {t(existing ? "save" : "section.create")}</Button>
      </div>}>
      {shown && (
        <div className={styles.form}>
          <p className={styles.hint}>{t("section.hint")}</p>
          <NameFields t={t} language={language} value={shown.name} touch={touch} onChange={s.setSectionName} />
          {existing && existing.count > 0 && <p className={styles.hint}>{t("section.not_empty", { n: existing.count })}</p>}
          <Reveal show={!!s.sectionProblem} gap={16}>
            <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.sectionProblem ? t(errorKey(s.sectionProblem)) : ""}</p>
          </Reveal>
        </div>
      )}
    </Modal>
  );
}

/** Sections (owner, 2026-12-13): every section with how many products it holds; a tap opens it to rename or remove it (the
 *  section window, with Back to this list), and Add section makes a new one. */
export function SectionsWindow({ t, language, s, touch }: P) {
  return (
    <Modal help={null} open={s.sectionsOpen} onClose={s.closeSections} title={t("sections.title")} icon={FolderCog}
      context={t("title")} closeLabel={t("close")} origin={s.sectionsFrom}
      footer={<div className={styles.actions}>
        <Button variant="primary" touch={touch} data-help="section-add" onClick={(e) => s.openSection(null, e.currentTarget.getBoundingClientRect())}>
          <Icon icon={Plus} />{t("section.add")}</Button>
      </div>}>
      {s.sections.length === 0
        ? <p className={styles.hint}>{t("sections.empty")}</p>
        : <div className={styles.choices}>
            {s.sections.map((x) => (
              <button key={x.id} type="button" className={styles.choice} data-help="section-open"
                onClick={(e) => s.openSection(x, e.currentTarget.getBoundingClientRect())}>
                <span className={styles.rowText}><span className={styles.cellName}>{isolate(s.name(x.name))}</span>
                  <span className={styles.subCell}>{t("sections.count", { n: x.count })}</span></span>
                <span className={styles.chev}><Icon icon={LANGUAGES[language].dir === "rtl" ? ChevronLeft : ChevronRight} size={16} /></span>
              </button>
            ))}
          </div>}
    </Modal>
  );
}

/** Removing a product or a section: red, because it cannot be undone here. */
export function RemoveModal({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const r = s.removing;
  const shown = useLast(r);
  const shownName = useLast(r ? s.removingName : null);
  return (
    <Modal help={null} open={r !== null} onClose={s.cancelRemove} title={t("remove.title", { name: isolate(shownName ?? "") })} icon={Trash2} tone="danger"
      context={t("title")} closeLabel={t("close")} origin={r?.from}
      footer={<div className={styles.actions}>
        <Button touch={touch} data-help="obvious" onClick={s.cancelRemove}>{t("cancel")}</Button>
        <Button variant="danger" touch={touch} loading={s.busy} data-help="remove-confirm" onClick={() => void s.confirmRemove()}>
          {t("remove")}</Button>
      </div>}>
      <p className={styles.hint}>{t(shown?.kind === "section" ? "remove.section_text" : "remove.product_text")}</p>
      <Reveal show={!!s.removeProblem} gap={16}>
        <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.removeProblem ? t(errorKey(s.removeProblem)) : ""}</p>
      </Reveal>
    </Modal>
  );
}

/** The menu's QR code (owner, 2026-12-11): the business's own page, go.fasolya.com/<slug>. A customer scans it with their
 *  phone's camera and taps the link it shows: the whole menu opens, with or without an account; ordering asks them to sign
 *  in (sql/RULES.md: LOOK BEFORE SIGNING IN). The link is written under it, with Copy link and Download, which saves the
 *  code as an image to print for the tables or the window. Always dark squares on a light card (QrCode), in both themes. */
export function QrWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <Modal help={null} open={s.qrOpen} onClose={s.closeQr} title={t("qr.title")} icon={QrIcon}
      context={t("title")} closeLabel={t("close")} origin={s.qrFrom}
      footer={<div className={styles.actions}>
        <Button touch={touch} viewOnlyOk data-help="obvious" onClick={() => s.copyMenuLink()}><Icon icon={Copy} />{t("qr.copy")}</Button>
        <Button variant="primary" touch={touch} viewOnlyOk data-help="qr-download" onClick={() => s.downloadQr()}><Icon icon={Download} />{t("qr.download")}</Button>
      </div>}>
      <div className={styles.form}>
        <div className={styles.qrBox}>{s.menuLink && <QrCode text={s.menuLink} label={t("qr.title")} size={220} />}</div>
        <p className={styles.qrLink} dir="ltr">{s.menuLink}</p>
        <p className={styles.hint}>{t("qr.hint")}</p>
      </div>
    </Modal>
  );
}

/** The saved notes (owner, 2026-12-13: moved here from Settings): each as a chip with ✕ to remove it at once, and the field to
 *  add one ("No onion"). Waiters tap them under a dish's note on the Bill; they print on the kitchen's ticket. */
export function NotesWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const viewOnly = useViewOnly();   // a hybrid business on its cloud address changes nothing (shared/ui/view-only.ts)
  return (
    <Modal help={null} open={s.notesOpen} onClose={s.closeNotes} title={t("notes.title")} icon={MessageSquareText}
      context={t("title")} closeLabel={t("close")} origin={s.notesFrom}>
      <div className={styles.form}>
        {s.notes === null ? (s.noteError ? (retryHelps(s.noteError) && <div><Button touch={touch} data-help="obvious" onClick={s.retryNotes}>{t("retry")}</Button></div>) : <Skeleton height={40} radius={10} />)
          : s.notes.length === 0 ? <p className={styles.hint}>{t("notes.empty")}</p> : (
          <div className={styles.noteChips}>
            {s.notes.map((n) => (
              <span key={n.id} className={styles.noteChip}>{isolate(n.text)}
                <button type="button" className={styles.noteX} data-help="note-remove" aria-label={t("notes.remove", { note: n.text })}
                  disabled={viewOnly || s.noteBusy !== null} onClick={() => void s.removeNote(n)}><Icon icon={X} size={13} /></button>
              </span>
            ))}
          </div>
        )}
        <form className={styles.noteAdd} onSubmit={(e) => { e.preventDefault(); void s.addNote(); }}>
          <Input label={t("notes.note")} touch={touch} maxLength={100} value={s.noteText} onChange={(e) => s.setNoteText(e.target.value)} />
          <Button type="submit" touch={touch} data-help="note-save" loading={s.noteBusy === "add"}>{t("notes.add")}</Button>
        </form>
        <p className={styles.hint}>{t("notes.hint")}</p>
        <Reveal show={s.noteError !== null} gap={0}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} size={18} />{s.noteError ? t(s.noteError) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}
