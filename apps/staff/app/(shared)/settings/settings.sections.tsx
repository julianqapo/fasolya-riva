// apps/staff/app/(shared)/settings/settings.sections.tsx — the Settings page's parts and windows, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): + Currency at the end of the top bar; the currencies as the shared
// Table (Currency, Symbol, Rate, and Base or Off; sorted by the heading tapped, 50 at a time), on the tablet and
// phone a list; "3 of 3 currencies" under it; closing the business set apart at the foot, in red; the currency picked in
// the detail column (its symbol and rate, "Taken at the counter" saved at once; Remove, Set rate, Edit); and the
// windows (add or edit a currency, remove one, its rate, close the business). Props in, callbacks out; no data access.
import { useViewOnly } from "@fasolya/ui/view-only";
import { AnimatePresence, m } from "motion/react";
import { duration, easing } from "@fasolya/ui/motion";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { ArrowLeftRight, ChevronLeft, ChevronRight, Coins, DoorClosed, Download, KeyRound, Link2, LocateFixed, MapPin, Plus, Server, Trash2,
  TriangleAlert, Wallet, Mail } from "lucide-react";
import { businessZone } from "@fasolya/services/zone";
import { photoBar } from "@fasolya/services/shop-pc";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import type { City, PaymentProvider } from "@fasolya/services/settings";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { PasswordRules } from "@fasolya/ui/components/PasswordRules";
import { ProgressBar } from "@fasolya/ui/components/ProgressBar";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { SettingsCurrency } from "@fasolya/services/settings";
import { AppearanceCard } from "@fasolya/ui/components/AppearanceCard";
import { PushSwitch, type PushSwitchProps } from "@fasolya/ui/components/PushSwitch";
import { useT } from "@fasolya/ui/language";
import { ViewOnlyProvider } from "@fasolya/ui/view-only";
import { downloadPage } from "../../unknown-address/unknown-address.logic.ts";
import { errorKey, PAY_FIELDS, PAY_NAMES, PAY_PROVIDERS, type Part, type SettingsState } from "./settings.logic.ts";

/** Where each provider takes a business's application (the window's Apply link). */
const PAY_APPLY: Record<PaymentProvider, string> = { zaincash: "https://zaincash.iq/business/business-wallet-registration",
  fastpay: "https://fast-pay.iq/integration", qicard: "https://developers-gate.qi.iq/" };
import styles from "./settings.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SettingsState; touch: boolean };

/** "1 USD = 1,310 IQD": the rate the way it is read, the stronger currency on the left. Isolated, so in Arabic, Syriac and
 *  Kurdish it keeps its order: unisolated, a right-to-left line showed it as "USD = 1.39 CAD 1" (owner, 2026-12-01). */
function rateLine(t: T, language: Language, code: string, baseCode: string, rate: number) {
  return isolate(rate >= 1 ? t("rate_line", { a: code, n: formatNumber(rate, language, rate % 1 ? 2 : 0), b: baseCode })
    : t("rate_line", { a: baseCode, n: formatNumber(1 / rate, language, 2), b: code }));
}
/** The rate cell; the base currency has no rate, and its Base badge sits beside it, so "—" (owner, 2026-12-07: "Base" twice in one row). */
const rateText = (t: T, language: Language, s: SettingsState, c: SettingsCurrency) =>
  (c.isBase ? "—" : c.rate && s.base ? rateLine(t, language, c.code, s.base.code, c.rate) : t("no_rate_short"));

/** + Currency: small, at the end of the top bar (the phone: under the large title). */
export function AddCurrency({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="currency-add" disabled={s.loading}
    onClick={(e) => s.open({ kind: "currency", currency: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} size={touch ? 18 : 14} />{t("add_short")}</Button>;
}

const columns = (t: T): Column[] => [{ id: "code", label: t("col.currency"), sortable: true }, { id: "symbol", label: t("col.symbol"), sortable: true },
  { id: "rate", label: t("col.rate"), end: true, sortable: true },
  { id: "state", label: "" }];
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>;
}
const badge = (t: T, c: SettingsCurrency) => (c.isBase ? <span className={styles.badgeOn}>{t("base_short")}</span>
  : c.isActive ? null : <span className={styles.badgeOff}>{t("off")}</span>);

/** The large screen: the currencies in the shared Table, as designed. */
export function CurrencyTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.list.map((c) => (
        <tr key={c.id} className={c.isActive ? "" : styles.faded} data-help="currency" aria-selected={s.current?.id === c.id} tabIndex={0}
          onClick={() => s.pick(c.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(c.id); } }}>
          <td><b className={styles.cellName}><bdi dir="ltr">{c.code}</bdi></b></td>
          <td>{isolate(c.symbol)}</td>
          <td className={`numeric ${styles.r}`}>{rateText(t, language, s, c)}</td>
          <td className={styles.r}>{badge(t, c)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same currencies as one rounded list, its sort and "3 of 3" above it. */
export function CurrencyList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.list.map((c, i) => (
            <ListRow key={c.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === c.id ? styles.sel : ""} ${c.isActive ? "" : styles.faded}`}
                data-help="currency" aria-pressed={chosen ? s.current?.id === c.id : undefined} onClick={() => s.pick(c.id)}>
                <span className={styles.rowText}><b className={styles.cellName}><bdi dir="ltr">{c.symbol === c.code ? c.code : `${c.code} ${c.symbol}`}</bdi></b>
                  <span className={styles.subCell}>{c.isBase ? t("all_totals", { code: c.code }) : rateText(t, language, s, c)}</span></span>
                {badge(t, c)}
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

/** Under the table: how many are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span></div>;
}

/** Closing the business: set apart at the foot, in red, with what it means. */
export function DangerZone({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.danger}>
      <div className={styles.inset}>
        <div className={styles.dangerRow}>
          <span className={styles.rowText}><b className={styles.dangerTitle}>{t("close.button")}</b><span className={styles.subCell}>{t("close.keep_short")}</span></span>
          <Button variant="danger" touch={touch} data-help="close-business" onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}>
            {t("close.button")}</Button>
        </div>
      </div>
    </div>
  );
}

/** The currency picked, in the detail column (on the phone, its own screen with Back). */
export function CurrencyDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Coins} /><p>{t("pick")}</p></div>}</aside>;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{t(c.isBase ? "state.base" : c.isActive ? "state.on" : "state.off")}</span>
        {/* a symbol the same as its code is said once: "IQD", never "IQD IQD" */}
        <b className={styles.headTitle}><bdi dir="ltr">{c.symbol === c.code ? c.code : `${c.code} ${c.symbol}`}</bdi></b>
      </div>
      <div className={styles.lines}>
        <div className={styles.line}><span className={styles.key}>{t("col.symbol")}</span><b>{isolate(c.symbol)}</b></div>   {/* isolated: "CA$" read as "$CA" in Arabic */}
        <div className={styles.line}><span className={styles.key}>{t("col.rate")}</span>
          <b className="numeric">{c.isBase ? t("all_totals", { code: c.code }) : c.rate && s.base ? rateLine(t, language, c.code, s.base.code, c.rate) : t("no_rate_short")}</b></div>
        <div className={styles.line}>
          <Switch on={c.isActive} label={t("field.offered")} touch={touch} data-help="currency-offered" disabled={c.isBase || s.saving}
            onChange={(on) => void s.setOffered(c, on)} className={styles.switchRow} />
        </div>
      </div>
      <div className={styles.acts}>
        {!c.isBase && <Button variant="danger" touch={touch} data-help="currency-delete"
          onClick={(e) => s.open({ kind: "remove", currency: c }, e.currentTarget.getBoundingClientRect())}>{t("remove")}</Button>}
        {!c.isBase && <Button touch={touch} data-help="currency-rate" onClick={(e) => s.open({ kind: "rate", currency: c }, e.currentTarget.getBoundingClientRect())}>
          {t("set_rate")}</Button>}
        <Button variant="primary" touch={touch} data-help="currency-edit" onClick={(e) => s.open({ kind: "currency", currency: c }, e.currentTarget.getBoundingClientRect())}>
          {t("edit")}</Button>
      </div>
    </aside>
  );
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p></Reveal>;
}

export function SettingsWindows({ t, s, touch }: P) {
  const w = s.win;
  const cw = w?.kind === "currency" ? w : null;
  const rw = w?.kind === "rate" ? w : null;
  const xw = w?.kind === "remove" ? w : null;
  const cwShow = useLast(cw);
  const rwShow = useLast(rw);
  const xwShow = useLast(xw);
  const base = s.base?.code ?? "";
  return (
    <>
      <Modal help={null} open={!!cw} onClose={s.close} title={cwShow?.currency ? t("edit_title", { code: cwShow.currency.code }) : t("add_currency")} icon={Coins} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveCurrency()}>
          {t(cwShow?.currency ? "save" : "add_currency")}</Button>}>
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("field.code")} touch={touch} dir="ltr" maxLength={3} autoCapitalize="characters" value={s.form.code} onChange={(e) => s.setForm("code", e.target.value)} />
            <Input label={t("field.symbol")} touch={touch} maxLength={10} value={s.form.symbol} onChange={(e) => s.setForm("symbol", e.target.value)} />
          </div>
          {cwShow?.currency && <p className={styles.hint}>{t("field.locked_hint")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={!!xw} onClose={s.close} tone="danger" title={xwShow ? t("remove_title", { code: xwShow.currency.code }) : ""} icon={Trash2} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="currency-delete-confirm" onClick={() => void s.saveCurrency()}>
          <Icon icon={Trash2} />{t("remove")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("remove_warning")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={!!rw} onClose={s.close} title={t("rate_title", { code: rwShow?.currency.code ?? "" })} icon={ArrowLeftRight} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveRate()}>{t("save_rate")}</Button>}>
        {rwShow && (
          <div className={styles.form}>
            <Choice label={t("rate_way")} value={s.form.direction} data-help="rate-way" touch={touch} fill onPick={(v) => s.setForm("direction", v)}
              options={[{ id: "base_per_unit", label: t("rate_q", { a: rwShow.currency.code, b: base }) }, { id: "units_per_base", label: t("rate_q", { a: base, b: rwShow.currency.code }) }]} />
            <Input label={t("rate_value", { b: s.form.direction === "base_per_unit" ? base : rwShow.currency.code })} touch={touch} inputMode="decimal" dir="ltr"
              value={s.form.rate} onChange={(e) => s.setForm("rate", e.target.value)} />
            <p className={styles.hint}>{t("rate_hint")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      <Modal help={null} open={w?.kind === "close"} onClose={s.close} title={t("close.button")} icon={DoorClosed} tone="danger" context={t("title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="close-confirm" disabled={!s.closeReady} onClick={() => void s.closeBusiness()}>
          <Icon icon={DoorClosed} />{t("close.confirm")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.what")}</p>
          <Input label={t("close.type", { word: t("close.word") })} touch={touch} value={s.form.confirm} onChange={(e) => s.setForm("confirm", e.target.value)} />
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
    </>
  );
}


/** General, Preferences, Currencies, Payments: the four parts of Settings, as Apple's segmented switch. */
export function PartStrip({ t, s }: Pick<P, "t" | "s">) {
  return <TileStrip label={t("part.label")} data-help="part" tiles={(["general", "preferences", "currencies", "payments"] as const).map((x) => ({ id: x, label: t(`part.${x}`) }))}
    selected={s.part} onPick={(id) => s.setPart(id as Part)} />;
}


/** A city's name in the person's language (English when it has none there), with its province. */
const cityName = (c: City, language: Language) => (language === "en" ? c.name.en : c.name[language] || c.name.en);

/** A small white card: its icon and title, its lines, and its button at the reading end. */
function Card({ icon, title, lines, extra, children }: { icon: typeof MapPin; title: string; lines: [string, string][]; extra?: React.ReactNode;
  children?: React.ReactNode }) {
  return (
    <section className={styles.card}>
      <h2 className={styles.cardTitle}><Icon icon={icon} size={14} />{title}</h2>
      {lines.map(([k, v]) => <span key={k} className={styles.cardLine}><span>{k}</span><span>{v}</span></span>)}
      {extra}
      {children && <span className={styles.cardActs}>{children}</span>}
    </section>
  );
}

/** Loading or failed, the same for the two parts that read the business (General, Payments). */
function bizState({ t, s, touch }: Pick<P, "t" | "s" | "touch">, shapes: number) {
  if (s.bizError && !s.biz) return <div className={styles.partBody}><div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.bizError)}</p>
    {retryHelps(s.bizError) && <Button touch={touch} data-help="obvious" onClick={s.retryBiz}>{t("retry")}</Button>}</div></div>;
  if (!s.biz) return <div className={styles.partBody}><div className={styles.cards}>{Array.from({ length: shapes }, (_, i) => <Skeleton key={i} height={150} radius={12} />)}</div></div>;
  return null;
}

/** The General part (owner, 2026-12-13): where the business is (customers find it by it), the owner's POS login, the link
 *  with Copy and "Show in Google", the shop PC, and closing the business, set apart in red. Each is changed in its window. */
export function GeneralPart({ t, language, s, touch }: P) {
  const viewOnly = useViewOnly();   // a hybrid business on its cloud address (shared/ui/view-only.ts); first, never skipped
  const state = bizState({ t, s, touch }, 3);
  if (state || !s.biz) return state;
  const l = s.biz.location;
  return (
    <div className={styles.partBody}>
      <div className={styles.cards}>
        <Card icon={MapPin} title={t("location.title")} lines={l ? [[t("location.city"), cityName(l.city, language)], [t("location.street"), l.street],
          [t("location.unit"), l.unit ?? "—"], [t("location.directions"), l.directions ?? "—"], [t("location.point"), t(l.point ? "set" : "not_set")]]
          : [[t("location.none"), ""]]}>
          <Button touch={touch} viewOnlyOk data-help="location-change" onClick={(e) => s.openBiz("location", e.currentTarget.getBoundingClientRect())}>{t(l ? "change" : "set_it")}</Button>
        </Card>
        {/* the owner's login email, read only, to the owner only, with either login (owner, 2026-12-20: an owner who works with
            the POS username forgets which email they signed up with) */}
        {s.isOwner && s.biz.ownerEmail && <Card icon={Mail} title={t("email.title")} lines={[[t("email.address"), isolate(s.biz.ownerEmail)]]} />}
        <Card icon={KeyRound} title={t("pos.title")} lines={[[t("pos.username"), s.biz.posUsername ?? t("pos.none")],
          [t("pos.password"), s.pc?.posResetAt ? t("pos.reset_waiting") : t(s.biz.posUsername ? "set" : "not_set")]]}>
          {/* a business on its shop PC, here on the cloud address (view only): only a new password, which the PC takes
              (OWNER PASSWORD FROM THE CLOUD RULE); everywhere else the whole login is changed here at once */}
          {viewOnly && s.biz.posUsername
            ? <Button touch={touch} viewOnlyOk data-help="pos-reset" onClick={(e) => s.openBiz("pos_reset", e.currentTarget.getBoundingClientRect())}>{t("pos.reset")}</Button>
            : <Button touch={touch} data-help="pos-change" onClick={(e) => s.openBiz("pos", e.currentTarget.getBoundingClientRect())}>{t(s.biz.posUsername ? "change" : "set_it")}</Button>}
        </Card>
        {/* the link name staff type at sign-in, and the link customers open (owner, 2026-12-06); under it, whether search
            engines may show that page (SEARCH LISTING RULE, owner 2026-12-12), on the cloud only: the shop PC of a hybrid
            business cannot read it (inSearch null), so it is not drawn there */}
        {s.slug && <Card icon={Link2} title={t("link.title")} lines={[[t("link.name"), isolate(s.slug)]]}
          extra={<>
            <span className={styles.cardLink}><span>{t("link.customers")}</span>
              <b><bdi dir="ltr">go.fasolya.com/<wbr />{s.slug}</bdi></b></span>
            {s.biz.inSearch !== null && <Switch on={s.biz.inSearch} label={t("link.search")} touch={touch} disabled={s.listing}
              onChange={(on) => void s.setInSearch(on)} className={styles.searchRow} viewOnlyOk data-help="link-search" />}
          </>}>
          <Button touch={touch} viewOnlyOk data-help="link-copy" onClick={() => s.copyLink()}>{t("link.copy")}</Button>
        </Card>}
        <ShopPcCard t={t} language={language} s={s} touch={touch} />
      </div>
      <DangerZone t={t} s={s} touch={touch} />
    </div>
  );
}

/** The Payments part (owner, 2026-12-13): every provider listed on the page, each in its own card, the ones set up first
 *  and then the rest, each group in the owner's order (PAY_PROVIDERS); no "add" button (owner: "it will just show the one that
 *  has been set as set, and those which are not set, as click to setup"). A card that changes group glides to its new place.
 *  On the shop PC's address, or for a login that cannot read them, one line on where they are set. */
export function PaymentsPart({ t, language, s, touch }: P) {
  const reduce = useReduceMotion();
  const state = bizState({ t, s, touch }, 3);
  if (state || !s.biz) return state;
  if (s.biz.payments === null) return <div className={styles.partBody}><div className={styles.empty}><Icon icon={Wallet} /><p>{t("pay.cloud_only")}</p></div></div>;
  // a stable sort: set up first, the rest after, each in PAY_PROVIDERS' order
  const order = [...PAY_PROVIDERS].sort((a, b) => Number(!s.savedPay(a)) - Number(!s.savedPay(b)));
  return (
    <div className={styles.partBody}>
      <div className={styles.cards}>
        {order.map((p) => (
          <m.div key={p} className={styles.cardWrap} layout="position" transition={reduce ? { duration: 0 } : { duration: duration.base / 1000, ease: easing.inOut }}>
            <ProviderCard provider={p} t={t} language={language} s={s} touch={touch} />
          </m.div>))}
      </div>
    </div>
  );
}

/** The Preferences part (owner, 2026-12-13): the person's own theme and language and this device's notifications, the same
 *  ones as in the user card's window (shared AppearanceCard and PushSwitch), so they are found where people look for them.
 *  They are the person's own, so they work on a view-only screen too. */
export function PreferencesPart({ notifications }: { notifications: PushSwitchProps }) {
  const shared = useT();
  return (
    <div className={styles.partBody}>
      <ViewOnlyProvider value={false}>
        <section className={styles.prefs}>
          <AppearanceCard t={shared} />
          <PushSwitch {...notifications} />
        </section>
      </ViewOnlyProvider>
    </div>
  );
}

/** When it happened, short: "30 Nov, 09:10" in the business's time zone. */
const when = (d: Date, language: Language) => formatDateTime(d, language, businessZone(), { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

/** The Shop PC (SERVER APPROVAL RULE): the business's PC and since when, the PC waiting for the owner (who asked and when)
 *  with Reject and Approve, and the mode with "Switch to the shop PC" once a PC is approved, or "Move back to the cloud" on
 *  a business working on its PC (SYNC BARRIER). A copy or a move under way shows its bar, percentage and time left.
 *  Approving, rejecting and moving back stay open on a hybrid business's cloud address (they exist only there); every
 *  change is in a window or at once. */
function ShopPcCard({ t, language, s, touch }: P) {
  const pc = s.pc;
  // on the shop PC's own address: this PC's version, the next one, and Update now (the owner; nothing installs by itself)
  if (!pc && s.pcVer) {
    const v = s.pcVer, a = v.available;
    const next = !a ? t("shoppc.ver_latest")
      : !a.ready ? t("shoppc.ver_downloading", { v: a.version })
      : t(a.back ? "shoppc.ver_back" : "shoppc.ver_ready", { v: a.version });
    return (
      <Card icon={Server} title={t("shoppc.this_pc")} lines={[[t("shoppc.version"), v.version], [t("shoppc.next"), next]]}
        extra={<Reveal show={!!v.problem} gap={8}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} size={18} />
          {v.problem ? t(errorKey(v.problem)) : ""}</p></Reveal>}>
        {a?.ready && <Button touch={touch} data-help="pc-update" onClick={(e) => s.openBiz("update_pc", e.currentTarget.getBoundingClientRect())}>
          {t("shoppc.update_now")}</Button>}
      </Card>
    );
  }
  if (!pc) {
    return (
      <section className={styles.card}>
        <h2 className={styles.cardTitle}><Icon icon={Server} size={14} />{t("shoppc.title")}</h2>
        {s.pcError
          ? <><p className={styles.hint} role="alert">{t(s.pcError)}</p>
              {retryHelps(s.pcError) && <span className={styles.cardActs}><Button touch={touch} viewOnlyOk data-help="pc-retry" onClick={s.retryPc}>{t("retry")}</Button></span>}</>
          : <Skeleton height={60} radius={8} />}
      </section>
    );
  }
  const mode = pc.switchRequestedTo === "hybrid" ? t("shoppc.mode_switching") : pc.switchRequestedTo === "cloud" ? t("shoppc.mode_moving")
    : t(pc.syncType === "hybrid" ? "shoppc.mode_hybrid" : "shoppc.mode_cloud");
  const lines: [string, string][] = [[t("shoppc.server"), pc.hasServer && pc.approvedAt ? t("shoppc.since", { date: when(pc.approvedAt, language) }) : t("shoppc.none")],
    [t("shoppc.mode"), mode]];
  if (pc.pending) lines.splice(1, 0, [t("shoppc.waiting"), pc.pending.requestedBy
    ? t("shoppc.asked", { name: pc.pending.requestedBy, date: when(pc.pending.requestedAt, language) }) : t("shoppc.asked_owner", { date: when(pc.pending.requestedAt, language) })]);
  // what the shop PC reports (report_local_server): its first copy as it goes (a bar), then its changes waiting and the
  // last arrival; during the move back to the cloud, the changes sent (a bar)
  if (pc.copy || pc.move) {
    // the bar under the lines says it
  } else if (pc.syncType === "hybrid" && pc.hasServer && pc.switchRequestedTo === null) {
    lines.push([t("shoppc.unsent"), pc.unsent === null ? t("shoppc.not_yet") : formatNumber(pc.unsent, language)],
      [t("shoppc.last_received"), pc.lastSyncedAt ? when(pc.lastSyncedAt, language) : t("shoppc.not_yet")]);
  }
  const problem = pc.syncProblem === "OUT_OF_TOUCH"
    ? (pc.pcSeenAt ? t("shoppc.problem.OUT_OF_TOUCH", { time: when(pc.pcSeenAt, language) }) : t("shoppc.problem.NEVER"))
    : pc.syncProblem === "STUCK" ? t("shoppc.problem.STUCK", { n: formatNumber(pc.unsent ?? 0, language) })
    : pc.syncProblem === "SWITCH_REFUSED" ? t("shoppc.problem.SWITCH_REFUSED") : "";
  const canSwitch = pc.hasServer && !pc.pending && pc.syncType === "cloud" && pc.switchRequestedTo === null;
  // back to the cloud from the shop PC (SYNC BARRIER step 1); asked again after a refusal, once someone looked
  const canMove = pc.hasServer && pc.syncType === "hybrid" && (pc.switchRequestedTo === null || pc.syncProblem === "SWITCH_REFUSED");
  // the move back to the cloud asked and not finished: taken back, the business stays on its shop PC (also after a refusal)
  const canCancelMove = pc.syncType === "hybrid" && pc.switchRequestedTo === "cloud";
  // the switch to the shop PC is still going on, and the copy is stuck or not wanted after all (GO BACK TO CLOUD)
  const canGoBack = pc.switchRequestedTo === "hybrid";
  const photos = pc.photos ? photoBar(pc.photos) : null;
  const bar = pc.copy ? <ProgressBar label={t("shoppc.copying")} done={pc.copy.rows} total={pc.copy.toCopy}
      detail={t("shoppc.copy_of", { done: formatNumber(pc.copy.rows, language), total: formatNumber(pc.copy.toCopy, language) })} />
    : pc.move ? <ProgressBar label={t("shoppc.moving")} done={pc.move.sent} total={pc.move.toSend}
      detail={t("shoppc.move_of", { done: formatNumber(pc.move.sent, language), total: formatNumber(pc.move.toSend, language) })} />
    // the photos after the tables (IMAGE SYNC RULE): the business already works; one bar while they move
    : photos ? <ProgressBar label={t("shoppc.photos")} done={photos.done} total={photos.total}
      detail={t(`shoppc.photos_${photos.kind}`, { done: formatNumber(photos.done, language), total: formatNumber(photos.total, language) })} /> : null;
  return (
    <Card icon={Server} title={t("shoppc.title")} lines={lines}
      extra={<><Reveal show={!pc.hasServer && !pc.pending} gap={8}><p className={styles.hint}>{t("shoppc.how")}</p></Reveal>
        <Reveal show={!!bar} gap={8}>{bar}</Reveal>
        <Reveal show={!!problem} gap={8}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} size={18} />{problem}</p></Reveal></>}>
      {/* also with a PC already there: a dead one is replaced by installing the app on another. */}
      {!pc.pending && <Button touch={touch} viewOnlyOk data-help="pc-download"
        onClick={() => { window.open(downloadPage(language), "_blank", "noopener"); }}>
        <Icon icon={Download} />{t("shoppc.download")}</Button>}
      {pc.pending && <Button touch={touch} viewOnlyOk loading={s.busy} data-help="pc-reject" onClick={() => void s.rejectPc()}>{t("shoppc.reject")}</Button>}
      {pc.pending && <Button variant="primary" touch={touch} viewOnlyOk data-help="pc-approve"
        onClick={(e) => s.openBiz("approve_pc", e.currentTarget.getBoundingClientRect())}>{t("shoppc.approve")}</Button>}
      {canSwitch && <Button touch={touch} data-help="pc-disconnect"
        onClick={(e) => s.openBiz("disconnect_pc", e.currentTarget.getBoundingClientRect())}>{t("shoppc.disconnect")}</Button>}
      {canSwitch && <Button variant="primary" touch={touch} data-help="pc-switch"
        onClick={(e) => s.openBiz("switch_pc", e.currentTarget.getBoundingClientRect())}>{t("shoppc.switch")}</Button>}
      {canCancelMove && <Button touch={touch} viewOnlyOk loading={s.busy} data-help="pc-cancel-move" onClick={() => void s.cancelMove()}>
        {t("shoppc.cancel_move")}</Button>}
      {canMove && <Button touch={touch} viewOnlyOk data-help="pc-move"
        onClick={(e) => s.openBiz("move_pc", e.currentTarget.getBoundingClientRect())}>{t("shoppc.move")}</Button>}
      {canGoBack && <Button touch={touch} viewOnlyOk data-help="pc-back"
        onClick={(e) => s.openBiz("back_pc", e.currentTarget.getBoundingClientRect())}>{t("shoppc.back")}</Button>}
    </Card>
  );
}

/** One provider's card on the Payments part (ONLINE PAYMENT GATEWAY RULE): the business's own ZainCash, FastPay or Qi Card
 *  account (0299), so customers pay straight from their phone. Not set up: "Not set up", what to ask the provider for, and
 *  Set up. Set up: its server, its ids, the secret's last 4 characters only, the provider's last answer, the switch that lets
 *  customers pay with it (faded until the provider accepted the logins), Test connection and Change. All stay open on a hybrid
 *  business's cloud address: payments live only there. */
function ProviderCard({ provider, t, language, s, touch }: P & { provider: PaymentProvider }) {
  const g = s.savedPay(provider), name = PAY_NAMES[provider];
  const open = (e: React.MouseEvent<HTMLButtonElement>) => s.openPay(provider, e.currentTarget.getBoundingClientRect());
  if (!g) {
    return (
      <Card icon={Wallet} title={name} lines={[[t("pay.provider"), t("pay.not_set")]]} extra={<p className={styles.hint}>{t(`pay.${provider}.step1`)}</p>}>
        <Button touch={touch} viewOnlyOk data-help="pay-setup" onClick={open}>{t("pay.setup")}</Button>
      </Card>
    );
  }
  return (
    <Card icon={Wallet} title={name} lines={[[t("pay.server"), t(g.testMode ? "pay.test_server" : "pay.live")]]}
      extra={<>
        {/* under their label, as the link: an id is one long word, and the check's answer and time share no line well */}
        {Object.keys(PAY_FIELDS[provider]).map((k) => (
          <span key={k} className={styles.cardLink}><span>{t(`pay.f.${k}`)}</span><b><bdi dir="ltr">{g.settings[k] || "—"}</bdi></b></span>))}
        <span className={styles.cardLink}><span>{t(`pay.${provider}.secret`)}</span><b><bdi dir="ltr">{`••••${g.secretLast4}`}</bdi></b></span>
        <span className={styles.cardLink}><span>{t("pay.checked")}</span>
          <b>{g.checkedAt ? t(g.checkPassed ? "pay.passed" : "pay.refused", { date: when(g.checkedAt, language) }) : "—"}</b></span>
        <Switch on={g.enabled} label={t("pay.online", { name })} touch={touch} disabled={s.paySwitching !== null || (!g.enabled && !g.checkPassed)}
          onChange={(on) => void s.setPayOn(provider, on)} className={styles.searchRow} viewOnlyOk data-help="pay-online" />
        <Reveal show={!g.checkPassed} gap={8}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} size={18} />{t("pay.fix", { name })}</p></Reveal>
      </>}>
      <Button touch={touch} viewOnlyOk data-help="pay-test" loading={s.testing === provider} disabled={s.testing !== null && s.testing !== provider}
        onClick={() => void s.testPayment(provider)}>{t("pay.test")}</Button>
      <Button touch={touch} viewOnlyOk data-help="pay-change" onClick={open}>{t("change")}</Button>
    </Card>
  );
}


/** The windows of the General and Payments parts: where the business is, the owner's POS login, a payment account. */
export function BusinessWindows({ t, language, s, touch }: P) {
  const w = s.win;
  return (
    <>
      <Modal help={null} open={w?.kind === "location"} onClose={s.close} title={t("location.title")} icon={MapPin} context={t("title")} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} viewOnlyOk loading={s.busy} data-help="location-save" onClick={() => void s.saveLocation()}>{t("save")}</Button>}>
        <div className={styles.form}>
          {s.loc.city ? (
            <div className={styles.picked}><span><b>{cityName(s.loc.city, language)}</b>{s.loc.city.province && <span className={styles.subCell}> · {s.loc.city.province}</span>}</span>
              <Button touch={touch} viewOnlyOk data-help="city-change" onClick={() => s.setLoc("city", null)}>{t("change")}</Button></div>
          ) : (
            <>
              <Input label={t("location.city_search")} touch={touch} value={s.loc.search} onChange={(e) => s.setLoc("search", e.target.value)} />
              <Reveal show={s.cities.length > 0}>
                <div className={styles.cityList}>
                  {s.cities.map((c) => (
                    <button key={c.id} type="button" className={styles.cityRow} data-help="city-pick" onClick={() => s.setLoc("city", c)}>
                      <b>{cityName(c, language)}</b>{c.province && <span className={styles.subCell}>{c.province}</span>}</button>
                  ))}
                </div>
              </Reveal>
              <Reveal show={!!s.citiesError}>
                <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.citiesError ? t(s.citiesError) : ""}</p>
              </Reveal>
            </>
          )}
          <div className={styles.pair}>
            <Input label={t("location.street")} touch={touch} maxLength={200} value={s.loc.street} onChange={(e) => s.setLoc("street", e.target.value)} />
            <Input label={t("location.unit")} touch={touch} maxLength={200} value={s.loc.unit} onChange={(e) => s.setLoc("unit", e.target.value)} />
          </div>
          <Input label={t("location.directions")} touch={touch} maxLength={500} value={s.loc.directions} onChange={(e) => s.setLoc("directions", e.target.value)} />
          <span className={styles.locate}>
            <Button touch={touch} viewOnlyOk data-help="locate" loading={s.loc.locating} onClick={s.locate}><Icon icon={LocateFixed} />{t("location.use_mine")}</Button>
            <span className={styles.hint}>{s.loc.latitude !== null ? t("location.point_taken") : t("location.point_hint")}</span>
          </span>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      {/* a provider's logins: checked with that provider before anything is saved; the secret is typed only to set or change it
          (the saved one is never shown) */}
      <Modal help={null} open={w?.kind === "payment"} onClose={s.close} title={PAY_NAMES[s.pay.provider]} icon={Wallet} context={t("pay.title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} viewOnlyOk loading={s.busy} data-help="pay-save" onClick={() => void s.savePayment()}>{t("pay.check_save")}</Button>}>
        {/* one provider per window (its card's Set up or Change); what changes inside (Test or Live, an error) glides (owner,
            2026-12-13: "it should grow slowly in smooth effect") */}
        <SmoothHeight><div className={styles.form}>
          {/* how to set it up, in three steps (owner, 2026-12-13: "simple, step one two three") */}
          <ol className={styles.steps}>
            <li>{t(`pay.${s.pay.provider}.step1`)} <a className={styles.stepLink} href={PAY_APPLY[s.pay.provider]} target="_blank"
              rel="noopener noreferrer" data-help="pay-apply">{t("pay.apply")}</a></li>
            <li>{t(`pay.${s.pay.provider}.step2`)}</li>
            <li>{t("pay.step3")}</li>
          </ol>
          {/* Test or Live only where test payments are taken (the development project); production is always live */}
          {s.biz?.testPayments && <Choice label={t("pay.server")} value={s.pay.testMode ? "test" : "live"} data-help="pay-mode" touch={touch} fill
            onPick={(v) => s.setPay("testMode", v === "test")} options={[{ id: "test", label: t("pay.test_server") }, { id: "live", label: t("pay.live") }]} />}
          <div className={styles.pair}>
            {Object.keys(PAY_FIELDS[s.pay.provider]).map((k) => (
              <Input key={`${s.pay.provider}-${k}`} label={t(`pay.f.${k}`)} touch={touch} dir="ltr" autoComplete="off" autoCapitalize="none" spellCheck={false}
                maxLength={100} value={s.pay.fields[k] ?? ""} onChange={(e) => s.setPayField(k, e.target.value)} />))}
            <Input label={t(`pay.${s.pay.provider}.secret`)} touch={touch} dir="ltr" type="password" autoComplete="off" maxLength={200}
              value={s.pay.secret} onChange={(e) => s.setPay("secret", e.target.value)} />
          </div>
          <Reveal show={!!s.savedPay(s.pay.provider)} gap={12}><p className={styles.hint}>{t("pay.keep_secret", { last4: s.savedPay(s.pay.provider)?.secretLast4 ?? "" })}</p></Reveal>
          <p className={styles.hint}>{s.pay.testMode ? t(`pay.${s.pay.provider}.hint_test`) : t("pay.hint_live", { name: PAY_NAMES[s.pay.provider] })}</p>
          <Problem t={t} code={s.problem} />
        </div></SmoothHeight>
      </Modal>

      <Modal help={null} open={w?.kind === "pos"} onClose={s.close} title={t("pos.title")} icon={KeyRound} context={t("title")} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.savePos()}>{t("save")}</Button>}>
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("pos.username")} touch={touch} dir="ltr" autoComplete="off" autoCapitalize="none" maxLength={40} value={s.pos.username}
              onChange={(e) => s.setPos("username", e.target.value)} />
            <Input label={t(s.biz?.posUsername ? "pos.new_password" : "pos.password")} touch={touch} dir="ltr" type="password" autoComplete="new-password" maxLength={72}
              value={s.pos.password} onChange={(e) => s.setPos("password", e.target.value)} />
          </div>
          <PasswordRules checks={s.posChecks} />
          {/* said here, not in the label: "(empty keeps it)" made the label two lines that spilled out of its field */}
          {s.biz?.posUsername && <p className={styles.hint}>{t("pos.keep_password")}</p>}
          <p className={styles.hint}>{t("pos.hint")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "pos_reset"} onClose={s.close} title={t("pos.reset_title")} icon={KeyRound} context={t("pos.title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<Button variant="primary" touch={touch} viewOnlyOk loading={s.busy} data-help="pos-reset-save" onClick={() => void s.savePosReset()}>{t("save")}</Button>}>
        <div className={styles.form}>
          <p className={styles.hint}>{t("pos.reset_for", { name: s.biz?.posUsername ?? "" })}</p>
          <Input label={t("pos.password")} touch={touch} dir="ltr" type="password" autoComplete="new-password" maxLength={72}
            value={s.pos.password} onChange={(e) => s.setPos("password", e.target.value)} />
          <PasswordRules checks={s.posChecks} />
          <p className={styles.hint}>{t("pos.reset_when")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "approve_pc"} onClose={s.close} title={t("shoppc.approve_title")} icon={Server} tone={s.pc?.hasServer ? "danger" : undefined}
        context={t("shoppc.title")} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} viewOnlyOk loading={s.busy} data-help="pc-approve-confirm" onClick={() => void s.approvePc()}>
          {t("shoppc.approve")}</Button>}>
        <div className={styles.form}>
          <p className={styles.hint}>{s.pc?.pending?.requestedBy ? t("shoppc.approve_what", { name: s.pc.pending.requestedBy }) : t("shoppc.approve_mine")}</p>
          {s.pc?.hasServer && <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.approve_old")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "update_pc"} onClose={s.close} title={t("shoppc.update_now")} icon={Server} context={t("shoppc.this_pc")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="pc-update-confirm" onClick={() => void s.updatePc()}>
          {t("shoppc.update_now")}</Button>}>
        <div className={styles.form}>
          <p className={styles.hint}>{t("shoppc.update_what", { v: s.pcVer?.available?.version ?? "" })}</p>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.update_pause")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "move_pc"} onClose={s.close} title={t("shoppc.move")} icon={Server} tone="danger" context={t("shoppc.title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} viewOnlyOk loading={s.busy} data-help="pc-move-confirm"
          onClick={() => void s.movePc()}>{t("shoppc.move")}</Button>}>
        <div className={styles.form}>
          <p className={styles.hint}>{t("shoppc.move_what")}</p>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.move_pause")}</p>
          <p className={styles.hint}>{t("shoppc.move_after")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "back_pc"} onClose={s.close} title={t("shoppc.back")} icon={Server} tone="danger" context={t("shoppc.title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} viewOnlyOk loading={s.busy} data-help="pc-back-confirm"
          onClick={() => void s.backPc()}>{t("shoppc.back")}</Button>}>
        <div className={styles.form}>
          <p className={styles.hint}>{t("shoppc.back_what")}</p>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.back_lost")}</p>
          <p className={styles.hint}>{t("shoppc.back_after")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "switch_pc"} onClose={s.close} title={t("shoppc.switch")} icon={Server} context={t("shoppc.title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} disabled={!s.pc?.ownerPosLogin} data-help="pc-switch-confirm"
          onClick={() => void s.switchPc()}>{t("shoppc.switch")}</Button>}>
        <div className={styles.form}>
          <p className={styles.hint}>{t("shoppc.switch_what")}</p>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.switch_pause")}</p>
          <p className={styles.hint}>{t("shoppc.switch_after")}</p>
          {!s.pc?.ownerPosLogin && <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.need_pos")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal help={null} open={w?.kind === "disconnect_pc"} onClose={s.close} title={t("shoppc.disconnect_title")} icon={Server} tone="danger"
        context={t("shoppc.title")} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="pc-disconnect-confirm"
          onClick={() => void s.disconnectPc()}>{t("shoppc.disconnect")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("shoppc.disconnect_what")}</p>
          <p className={styles.hint}>{t("shoppc.disconnect_after")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
    </>
  );
}
