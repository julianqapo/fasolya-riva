// apps/staff/app/(shared)/menu/menu.sections.tsx — the Menu page's parts, the same in every layout; each view arranges
// them: the sections (tiles on the header band), the products of the open section as cards with their
// "sold now" switch, the product form, and the windows (a section's name, removing). Props in, callbacks out; no data access.
import { AnimatePresence, m } from "motion/react";
import { ChefHat, ChevronDown, Package, Pencil, Plus, Search, TriangleAlert, Trash2, UtensilsCrossed, FolderPlus, Languages } from "lucide-react";
import { useState } from "react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { StatusPill } from "@fasolya/ui/components/StatusPill";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileAdd, TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatMoney, formatNumber, isolate, LANGUAGES, type Language } from "@fasolya/ui/i18n";
import { UNITS, type MenuProduct } from "@fasolya/services/menu";
import type { LocalText } from "@fasolya/services/text";
import { errorKey, type MenuState } from "./menu.logic.ts";
import styles from "./menu.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: MenuState; touch: boolean };

const money = (s: MenuState, language: Language, n: number) => formatMoney(n, s.currency.code, s.currency.decimals, language);

/** The sections on the page's header band, every size: one tile each with how many products it holds, the open one a
 *  white tile; the dashed "+" adds a section (the bright look, 2026-11-27). */
export function SectionStrip({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <TileStrip label={t("sections")} data-help="section-pick" selected={s.query ? null : s.section?.id ?? null}
      tiles={s.sections.map((x) => ({ id: x.id, label: s.name(x.name), count: formatNumber(x.count, language) }))}
      onPick={(id) => s.pickSection(Number(id))}>
      <TileAdd label={t("section.add")} data-help="section-add" onClick={(e) => s.openSection(null, e.currentTarget.getBoundingClientRect())} />
    </TileStrip>
  );
}

/** The add-a-section button where a new menu starts (no section yet). */
export function AddSection({ t, s }: Pick<P, "t" | "s">) {
  return (
    <Button data-help="section-add" onClick={(e) => s.openSection(null, e.currentTarget.getBoundingClientRect())}>
      <Icon icon={FolderPlus} />{t("section.add")}
    </Button>
  );
}

/** The products panel's title: the open section, or "Search results" while searching. */
export const productsTitle = (t: T, s: MenuState) => (s.query.trim() ? t("results") : s.section ? s.name(s.section.name) : t("title"));
/** The product panel's or window's title: "New product", or the open product's name. */
export const editorTitle = (t: T, s: MenuState) => (s.editing === "new" ? t("product.new") : s.current ? s.name(s.current.name) : t("editor.title"));

/** The button beside the products panel's title that renames or removes the open section. */
export function EditSection({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  if (!s.section || s.query.trim()) return null;
  const sec = s.section;
  return (
    <button type="button" className={`${styles.iconButton} ${touch ? styles.touchIcon : ""}`} aria-label={t("section.edit")}
      title={t("section.edit")} data-help="section-edit" onClick={(e) => s.openSection(sec, e.currentTarget.getBoundingClientRect())}>
      <Icon icon={Pencil} />
    </button>
  );
}

/** The search over every section, and the products of the open section (or what the search found). */
export function ProductList({ t, language, s, touch }: P) {
  if (s.loadError) return (
    <div className={styles.empty}><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      <Button data-help="retry" touch={touch} onClick={s.retry}>{t("retry")}</Button></div>
  );
  return (
    <div className={styles.listArea}>
      <div className={styles.search}>
        <Icon icon={Search} />
        <Input label={t("search")} touch={touch} type="search" value={s.query} onChange={(e) => s.setQuery(e.target.value)} />
      </div>
      {s.loading ? <div className={styles.skeleton} aria-busy /> : s.products.length === 0 ? (
        <div className={styles.empty}><Icon icon={UtensilsCrossed} /><p>{t(s.query.trim() ? "empty.search" : s.sections.length ? "empty.section" : "empty.menu")}</p>
          {/* a new business: the first step is right here */}
          {!s.sections.length && !s.query.trim() && <AddSection t={t} s={s} />}</div>
      ) : (
        <div className={styles.rows}>
          <AnimatePresence mode="popLayout" initial={false}>
            {s.products.map((p, i) => (
              <ListRow key={p.id} index={i}><ProductRow t={t} language={language} s={s} touch={touch} p={p} /></ListRow>
            ))}
          </AnimatePresence>
        </div>
      )}
    </div>
  );
}

/** One product as a card: its kind in a ring (made here or from stock), the "sold now" switch, its name (wrapping, never
 *  cut), its unit and stock left, and its price (the bright look, 2026-11-27). */
function ProductRow({ t, language, s, touch, p }: P & { p: MenuProduct }) {
  const open = s.editing === p.id;
  return (
    <div className={[styles.product, open && styles.open, !p.isActive && styles.off].filter(Boolean).join(" ")}>
      <div className={styles.cardTop}>
        <span className={`${styles.ring} ${p.isPrepared ? styles.ringKitchen : styles.ringStock}`}><Icon icon={p.isPrepared ? ChefHat : Package} /></span>
        <Switch on={p.isActive} label={t(p.isActive ? "sold_now" : "sold_out")} hideLabel touch={touch} disabled={s.switching.has(p.id)}
          data-help="product-active" onChange={() => void s.toggleActive(p)} />
      </div>
      <button type="button" className={styles.productMain} aria-pressed={open} data-help="product-pick" onClick={() => s.openProduct(p)}>
        <strong>{s.name(p.name)}</strong>
        <span className={styles.meta}>
          {/* the ring already says made here or from stock; only stock has a count to show */}
          {p.isActive ? t(`unit.${p.unit}`) : t("sold_out")}{p.isPrepared ? "" : ` · ${t("stock_left", { n: formatNumber(p.stock, language) })}`}
        </span>
        {p.price === null ? <StatusPill tone="highlight" label={t("no_price")} />
          : <span className={`numeric ${styles.price}`}>{money(s, language, p.price)}</span>}
      </button>
    </div>
  );
}

/** The add-a-product button (a panel's footer, or the phone's bottom bar). */
export function AddProduct({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <Button variant="primary" touch={touch} className={styles.wide} data-help="product-add" disabled={s.sections.length === 0}
      onClick={s.newProduct}><Icon icon={Plus} />{t("product.add")}</Button>
  );
}

/** A name in the person's own language first; the other three open under it when asked (each is optional: a language
 *  left empty shows another filled one). */
function NameFields({ t, language, value, onChange, touch }: { t: T; language: Language; value: LocalText; touch: boolean;
  onChange: (lang: keyof LocalText, v: string) => void }) {
  const [more, setMore] = useState(false);
  const others = (Object.keys(LANGUAGES) as Language[]).filter((l) => l !== language);
  return (
    <div className={styles.names}>
      <Input label={t("field.name")} touch={touch} value={value[language] ?? ""} maxLength={120} onChange={(e) => onChange(language, e.target.value)} />
      <button type="button" className={styles.more} aria-expanded={more} data-help="name-languages" onClick={() => setMore((v) => !v)}>
        <Icon icon={Languages} size={18} />{t("field.other_languages")}
        <m.span className={styles.chev} animate={{ rotate: more ? 180 : 0 }}><Icon icon={ChevronDown} size={18} /></m.span>
      </button>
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

/** The product form: name, section, kind (kitchen or stock), unit, price, cost (kitchen only), sold now. */
export function ProductFields({ t, language, s, touch }: P) {
  const f = s.form;
  const locked = s.current?.locked ?? false;
  const code = s.currency.code;
  const kindClass = `${styles.kind} ${touch ? styles.touchKind : ""}`;
  return (
    <div className={styles.form}>
      <NameFields t={t} language={language} value={f.name} touch={touch} onChange={s.setName} />
      <Select label={t("field.section")} touch={touch} value={f.idMenu ?? ""} placeholder={t("field.choose")}
        onChange={(e) => s.setField("idMenu", Number(e.target.value))}
        options={s.sections.map((x) => ({ value: String(x.id), label: s.name(x.name) }))} />
      <div className={styles.fieldGroup}>
        <div className={styles.kinds} role="radiogroup" aria-label={t("field.kind")}>
          <button type="button" role="radio" aria-checked={f.isPrepared} disabled={locked} className={kindClass} data-help="kind-kitchen"
            onClick={() => s.setField("isPrepared", true)}><Icon icon={ChefHat} /><span>{t("kind.kitchen")}</span></button>
          <button type="button" role="radio" aria-checked={!f.isPrepared} disabled={locked} className={kindClass} data-help="kind-stock"
            onClick={() => s.setField("isPrepared", false)}><Icon icon={Package} /><span>{t("kind.stock")}</span></button>
        </div>
        <p className={styles.hint}>{t(locked ? "kind.locked" : f.isPrepared ? "kind.kitchen_hint" : "kind.stock_hint")}</p>
      </div>
      <Select label={t("field.unit")} touch={touch} value={f.unit} disabled={locked} onChange={(e) => s.setField("unit", e.target.value as typeof f.unit)}
        options={UNITS.map((u) => ({ value: u, label: t(`unit.${u}`) }))} />
      <div className={styles.pair}>
        <Input label={t("field.price", { code })} touch={touch} inputMode="decimal" dir="ltr" value={f.price}
          onChange={(e) => s.setField("price", e.target.value)} />
        <Reveal show={f.isPrepared}>
          <Input label={t("field.cost", { code })} touch={touch} inputMode="decimal" dir="ltr" value={f.cost}
            onChange={(e) => s.setField("cost", e.target.value)} />
        </Reveal>
      </div>
      <p className={styles.hint}>{t(f.price.trim() ? "price.hint" : "price.none")}</p>
      <Switch on={f.isActive} label={t("sold_now")} touch={touch} className={styles.soldNow} data-help="product-active"
        onChange={(on) => s.setField("isActive", on)} />
      <Reveal show={!!s.problem} gap={14}>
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
      <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="product-save" onClick={() => void s.save()}>
        {t(s.editing === "new" ? "product.create" : "save")}
      </Button>
    </div>
  );
}

/** The product window (ADD AND CHANGE IN A WINDOW): adding or changing a product happens here on every screen, so the
 *  page keeps the products in view; a sheet from the bottom on a phone, with Save under the thumb. */
export function ProductWindow({ t, language, s, touch }: P) {
  return (
    <Modal open={s.editing !== null} onClose={s.closeProduct} title={editorTitle(t, s)} icon={s.form.isPrepared ? ChefHat : Package}
      context={t("title")} closeLabel={t("close")} footer={<ProductActions t={t} s={s} touch={touch} />}>
      <ProductFields t={t} language={language} s={s} touch={touch} />
    </Modal>
  );
}

/** A section's name: adding one, or renaming the open one, with Remove for a section that holds no product. */
export function SectionModal({ t, language, s, touch }: P) {
  const f = s.sectionForm;
  const existing = f?.id != null ? s.sections.find((x) => x.id === f.id) ?? null : null;
  return (
    <Modal open={f !== null} onClose={s.closeSection} title={t(existing ? "section.edit" : "section.add")} icon={FolderPlus}
      context={t("title")} closeLabel={t("close")} origin={f?.from}
      footer={<div className={styles.actions}>
        {existing && (
          <Button variant="quietDanger" touch={touch} data-help="section-remove" disabled={s.busy || existing.count > 0}
            onClick={(e) => s.askRemove("section", existing.id, e.currentTarget.getBoundingClientRect())}><Icon icon={Trash2} />{t("remove")}</Button>
        )}
        <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="section-save" onClick={() => void s.saveSection()}>
          {t(existing ? "save" : "section.create")}</Button>
      </div>}>
      {f && (
        <div className={styles.form}>
          <p className={styles.hint}>{t("section.hint")}</p>
          <NameFields t={t} language={language} value={f.name} touch={touch} onChange={s.setSectionName} />
          {existing && existing.count > 0 && <p className={styles.hint}>{t("section.not_empty", { n: existing.count })}</p>}
          <Reveal show={!!s.sectionProblem} gap={14}>
            <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.sectionProblem ? t(errorKey(s.sectionProblem)) : ""}</p>
          </Reveal>
        </div>
      )}
    </Modal>
  );
}

/** Removing a product or a section: red, because it cannot be undone here. */
export function RemoveModal({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const r = s.removing;
  return (
    <Modal open={r !== null} onClose={s.cancelRemove} title={t("remove.title", { name: isolate(s.removingName) })} icon={Trash2} tone="danger"
      context={t("title")} closeLabel={t("close")} origin={r?.from}
      footer={<div className={styles.actions}>
        <Button touch={touch} data-help="remove-cancel" onClick={s.cancelRemove}>{t("cancel")}</Button>
        <Button variant="danger" touch={touch} className={styles.grow} loading={s.busy} data-help="remove-confirm" onClick={() => void s.confirmRemove()}>
          {t("remove")}</Button>
      </div>}>
      <p className={styles.hint}>{t(r?.kind === "section" ? "remove.section_text" : "remove.product_text")}</p>
      <Reveal show={!!s.removeProblem} gap={14}>
        <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.removeProblem ? t(errorKey(s.removeProblem)) : ""}</p>
      </Reveal>
    </Modal>
  );
}
