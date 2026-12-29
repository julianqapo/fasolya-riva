// apps/admin/app/businesses/businesses.sections.tsx — the Businesses page's parts; each view arranges them: the type and status
// chips and the search in the top bar; every business as the shared Table (large screen) or one list (tablet, phone), "20 of
// 312" under it; the business picked in its window (its details, its months with Reverse, what admins did to it), the "Add a
// month" window and the "Take back this month" window. Props in, callbacks out; no data access.
import { CalendarPlus, CalendarX2, Store } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { SearchField } from "@fasolya/ui/components/SearchField";
import { Select } from "@fasolya/ui/components/Select";
import { ChipSelect, loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import type { Language } from "@fasolya/ui/i18n";
import type { BusinessFilter, BusinessRow } from "@fasolya/services/admin";
import { Empty, Failed, Line, Pill, Placeholders, Row, Rows, Section, statusTone } from "../parts.tsx";
import { day, price, when } from "../format.ts";
import { STATUSES, type BusinessesState } from "./businesses.logic.ts";
import styles from "./businesses.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: BusinessesState; touch: boolean; rtl: boolean };

/** All types ▾ and All ▾ (status), then the search: the page's tools in the top bar. */
export function Tools({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return (
    <span className={styles.tools}>
      <ChipSelect label={t("filter.type")} data-help="biz-type" value={s.type ?? ""} onChange={(v) => s.setType(v || null)} options={s.typeOptions} />
      <ChipSelect label={t("filter.status")} data-help="biz-status" value={s.status} onChange={(v) => s.setStatus(v as BusinessFilter)}
        options={STATUSES.map((x) => ({ value: x, label: t(`filter.${x}`) }))} />
      <SearchField label={t("search")} value={s.search} onChange={s.setSearch} wide={wide} maxLength={100} />
    </span>
  );
}

const columns = (t: T): Column[] => [{ id: "name", label: t("col.name"), sortable: true }, { id: "type", label: t("col.type") },
  { id: "status", label: t("col.status") }, { id: "created_at", label: t("col.created"), sortable: true },
  { id: "subscribed_until", label: t("col.until"), sortable: true }, { id: "last_activity_at", label: t("col.activity"), sortable: true }];

const statusWord = (t: T, b: Pick<BusinessRow, "status" | "is_active">) => t(`status.${b.status}`);

/** The large screen: every business in the shared Table; a row opens its window. */
export function BizTable({ t, language, s }: Omit<P, "touch" | "rtl">) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.rows.length === 0 && <Empty icon={Store} text={t("empty")} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={6}><Placeholders n={1} /></td></tr>)}
      {s.rows.map((b) => (
        <tr key={b.id} data-help="biz-row" tabIndex={0} aria-selected={s.picked === b.id} onClick={() => s.open(b.id)}
          onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.open(b.id); } }}>
          <td><b dir="auto">{b.name}</b><span className={styles.sub}><bdi dir="ltr">{b.organization_slug}</bdi></span></td>
          <td>{t(`type.${b.business_type}`)}</td>
          <td><Pill tone={statusTone(b.status)} label={statusWord(t, b)} /></td>
          <td className="numeric">{day(b.created_at, language, t)}</td>
          <td className="numeric">{day(b.subscribed_until, language, t)}</td>
          <td className="numeric">{when(b.last_activity_at, language, t)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same businesses as one list, its sort and "20 of 312" above it. */
export function BizList({ t, language, s, rtl }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch />;
  if (!s.loading && s.rows.length === 0) return <Empty icon={Store} text={t("empty")} />;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.count}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <Rows>
        {s.loading && <Placeholders n={4} />}
        {s.rows.map((b, i) => (
          <Row key={b.id} index={i} rtl={rtl} help="biz-row" onOpen={() => s.open(b.id)}
            title={<span dir="auto">{b.name}</span>}
            sub={<>{t(`type.${b.business_type}`)} · {t("until_short", { when: day(b.subscribed_until, language, t) })}</>}
            end={<Pill tone={statusTone(b.status)} label={statusWord(t, b)} />} />
        ))}
      </Rows>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}>{t("legend", { n: loadedOf(t, language, s.paging) })}</div>;
}

/** The business picked, its "Add a month" and its "Take back this month": three windows, one open at a time. */
export function Windows({ t, language, s, touch }: Omit<P, "rtl">) {
  const d = s.detail.data;
  const name = d?.business.name ?? t("title");
  const closed = !!d?.business.closed_at;
  return (
    <>
      <Modal open={s.win === "detail"} onClose={s.close} title={name} icon={Store} context={t("title")} closeLabel={t("close")} wide help={null}
        footer={<Button variant="primary" touch={touch} data-help="add-month" disabled={!d || closed} onClick={s.startAdd}>{t("add_month")}</Button>}>
        {s.detailError ? <Failed t={t} error={s.detailError} onRetry={() => void s.detail.retry()} touch={touch} />
          : !d ? <Placeholders n={6} /> : (
          <div className={styles.detail}>
            <Section title={t("detail.about")}>
              <Line label={t("detail.status")}><Pill tone={statusTone(d.business.status)} label={t(`status.${d.business.status}`)} /></Line>
              <Line label={t("detail.link")}><span dir="ltr">go.fasolya.com/{d.business.organization_slug}</span></Line>
              <Line label={t("detail.email")}><span dir="ltr">{d.business.email ?? t("none")}</span></Line>
              <Line label={t("col.type")}>{t(`type.${d.business.business_type}`)} · {t(`sync.${d.business.sync_type}`)}</Line>
              <Line label={t("col.created")}>{day(d.business.created_at, language, t)}</Line>
              <Line label={t("col.until")}>{day(d.business.subscribed_until, language, t)}</Line>
              <Line label={t("col.activity")}>{when(d.business.last_activity_at, language, t)}</Line>
              {closed && <Line label={t("detail.closed")}>{day(d.business.closed_at, language, t)}</Line>}
            </Section>
            <Section title={t("detail.months")}>
              {d.months.length === 0 ? <Empty text={t("detail.no_months")} /> : d.months.map((m) => (
                <div key={m.id} className={styles.month}>
                  <span className={styles.monthText}>
                    <b>{m.plan_name} · {price(m.price, m.currency, language)}</b>
                    <span className={styles.sub}>{day(m.starts_at, language, t)} → {day(m.expire_at, language, t)} · {t(`source.${m.source}`)}
                      {m.reversed_at && <> · <span className={styles.bad}>{t("detail.reversed_at", { when: day(m.reversed_at, language, t) })}</span></>}</span>
                  </span>
                  {m.can_reverse && <Button touch={touch} data-help="reverse-month" onClick={() => s.startReverse(m)}>{t("reverse")}</Button>}
                </div>
              ))}
            </Section>
            <Section title={t("detail.actions")}>
              {d.actions.length === 0 ? <Empty text={t("detail.no_actions")} /> : d.actions.map((a) => (
                <Line key={a.id} label={when(a.created_at, language, t)}>
                  {t(`action.${a.action}`)} · <span dir="ltr">{a.admin_email}</span><span className={styles.reason} dir="auto">{a.reason}</span>
                </Line>
              ))}
            </Section>
          </div>
        )}
      </Modal>

      <Modal open={s.win === "add"} onClose={s.close} title={t("add_month")} icon={CalendarPlus} context={name} closeLabel={t("close")} help={null}
        back={{ label: name, onBack: s.backToDetail }} frozen={s.frozen}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="save-month" onClick={s.addMonth}>{t(s.frozen ? "try_again" : "add_month.save")}</Button>}>
        <div className={styles.form}>
          <p className={styles.note}>{t("add_month.line")}</p>
          <Select label={t("add_month.plan")} touch={touch} value={s.plan} placeholder={t("add_month.choose")} onChange={(e) => s.setPlan(e.target.value)}
            options={(d?.plans ?? []).map((p) => ({ value: String(p.id), label: `${p.name} · ${price(p.price, p.currency, language)}` }))} />
          <Input label={t("reason")} touch={touch} maxLength={500} value={s.reason} onChange={(e) => s.setReason(e.target.value)} dir="auto" />
          <Problem t={t} s={s} />
        </div>
      </Modal>

      <Modal open={s.win === "reverse"} onClose={s.close} title={t("reverse.title")} icon={CalendarX2} tone="danger" context={name} closeLabel={t("close")} help={null}
        back={{ label: name, onBack: s.backToDetail }}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="reverse-save" onClick={s.reverse}>{t("reverse")}</Button>}>
        <div className={styles.form}>
          {s.month && <p className={styles.note}>{s.month.plan_name} · {day(s.month.starts_at, language, t)} → {day(s.month.expire_at, language, t)}</p>}
          <p className={styles.warning} role="note">{t("reverse.warning")}</p>
          <Input label={t("reason")} touch={touch} maxLength={500} value={s.reason} onChange={(e) => s.setReason(e.target.value)} dir="auto" />
          <Problem t={t} s={s} />
        </div>
      </Modal>
    </>
  );
}

function Problem({ t, s }: { t: T; s: BusinessesState }) {
  return <Reveal show={!!s.problem} gap={0}><p className={styles.error} role="alert">{s.problem ? t(s.problem) : ""}</p></Reveal>;
}
