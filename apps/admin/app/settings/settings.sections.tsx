// apps/admin/app/settings/settings.sections.tsx — the admin app's Settings parts; each view arranges them: the admins (+ Admin,
// Switch off, Delete; never on oneself or on support@fasolya.com, the main admin), the alert emails (+ Email, Remove), this device's notifications, what every admin did (newest first, 20 at a
// time), and the one change window with its reason. Props in, callbacks out; no data access.
import { BellRing, History, Mail, MailMinus, MailPlus, UserMinus, UserPlus, Users, UserX } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { PushSwitch } from "@fasolya/ui/components/PushSwitch";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { loadedOf, PageEnd } from "@fasolya/ui/components/Table";
import type { Language } from "@fasolya/ui/i18n";
import { Empty, Failed, Pill, Placeholders, Row, Rows, Section } from "../parts.tsx";
import { day, when } from "../format.ts";
import type { SettingsState } from "./settings.logic.ts";
import styles from "./settings.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SettingsState; touch: boolean; rtl: boolean };

/** Who may open the admin app: each admin, whether they ever signed in, Switch off and Delete (never on oneself, nor on
 *  support@fasolya.com, shown as the main admin: ADMIN_KEPT). */
export function AdminsPart({ t, language, s, touch, rtl }: P) {
  const a = s.admins;
  return (
    <Section title={t("admins.title")} end={<Button touch={touch} data-help="add-admin" onClick={() => s.open({ kind: "add_admin" })}>{t("admins.add")}</Button>}>
      {a.error ? <Failed t={t} error={a.error} onRetry={a.retry} touch={touch} /> : !a.rows ? <Placeholders n={2} />
        : a.rows.length === 0 ? <Empty icon={Users} text={t("admins.none")} /> : (
        <Rows bare>{a.rows.map((x, i) => (
          <Row key={x.id} index={i} rtl={rtl} title={<span dir="ltr">{x.email}</span>}
            sub={x.disabled_at ? t("admins.off_since", { when: day(x.disabled_at, language, t) })
              : `${t("admins.since", { when: day(x.created_at, language, t) })} · ${t(x.signed_in ? "admins.signed_in" : "admins.never_signed_in")}`}
            end={x.me ? <Pill tone="primary" label={t("admins.you")} /> : x.kept ? <Pill tone="secondary" label={t("admins.kept")} /> : (
              <span className={styles.rowEnd}>
                {x.disabled_at ? <Pill tone="highlight" label={t("admins.off")} />
                  : <Button touch={touch} data-help="disable-admin" onClick={() => s.open({ kind: "disable_admin", admin: x })}>{t("admins.disable")}</Button>}
                <Button touch={touch} data-help="delete-admin" onClick={() => s.open({ kind: "delete_admin", admin: x })}>{t("admins.delete")}</Button>
              </span>)} />
        ))}</Rows>
      )}
    </Section>
  );
}

/** Where the alert emails go: each address, who added it, and Remove. */
export function EmailsPart({ t, language, s, touch, rtl }: P) {
  const e = s.emails;
  return (
    <Section title={t("emails.title")} end={<Button touch={touch} data-help="add-email" onClick={() => s.open({ kind: "add_email" })}>{t("emails.add")}</Button>}>
      {e.error ? <Failed t={t} error={e.error} onRetry={e.retry} touch={touch} /> : !e.rows ? <Placeholders n={2} />
        : e.rows.length === 0 ? <Empty icon={Mail} text={t("emails.none")} /> : (
        <Rows bare>{e.rows.map((x, i) => (
          <Row key={x.id} index={i} rtl={rtl} title={<span dir="ltr">{x.email}</span>}
            sub={<>{t("emails.added", { when: day(x.added_at, language, t) })} · <span dir="ltr">{x.added_by}</span></>}
            end={<Button touch={touch} data-help="remove-email" onClick={() => s.open({ kind: "remove_email", email: x })}>{t("emails.remove")}</Button>} />
        ))}</Rows>
      )}
    </Section>
  );
}

/** This device: whether alerts reach it as notifications. */
export function DevicePart({ t, s }: Pick<P, "t" | "s">) {
  return (
    <Section title={t("device.title")}>
      <div className={styles.device}><span className={styles.deviceLine}><Icon icon={BellRing} size={16} />{t("device.line")}</span><PushSwitch {...s.push} /></div>
    </Section>
  );
}

/** What every admin did, newest first: who, what, on which business, and why. */
export function LogPart({ t, language, s, touch, rtl }: P) {
  const l = s.log;
  return (
    <Section title={t("log.title")} end={l.paging.total > 0 ? <span className={styles.count}>{loadedOf(t, language, l.paging)}</span> : undefined}>
      {l.error ? <Failed t={t} error={l.error} onRetry={l.retry} touch={touch} /> : (!l.loading && l.rows.length === 0) ? <Empty icon={History} text={t("log.none")} /> : (
        <>
          <Rows bare>
            {l.loading && <Placeholders n={3} />}
            {l.rows.map((a, i) => (
              <Row key={a.id} index={i} rtl={rtl}
                title={<>{t(`action.${a.action}`)}{a.business_name ? <> · <span dir="auto">{a.business_name}</span></> : null}</>}
                sub={<><span dir="ltr">{a.admin_email}</span> · {when(a.created_at, language, t)}<span className={styles.reason} dir="auto">{a.reason}</span></>} />
            ))}
          </Rows>
          <PageEnd t={t} language={language} paging={l.paging} />
        </>
      )}
    </Section>
  );
}

const WIN = {
  add_admin: { icon: UserPlus, danger: false }, add_email: { icon: MailPlus, danger: false },
  disable_admin: { icon: UserMinus, danger: true }, delete_admin: { icon: UserX, danger: true }, remove_email: { icon: MailMinus, danger: true },
} as const;

/** The one change window: an email for an add, whom it is about for a removal, and the reason, kept on the log. */
export function ChangeWindow({ t, s, touch }: Omit<P, "language" | "rtl">) {
  const w = s.win;
  const kind = w?.kind ?? "add_admin";
  const who = w?.kind === "disable_admin" || w?.kind === "delete_admin" ? w.admin.email : w?.kind === "remove_email" ? w.email.email : null;
  return (
    <Modal open={!!w} onClose={s.close} title={t(`win.${kind}.title`)} icon={WIN[kind].icon} tone={WIN[kind].danger ? "danger" : undefined}
      context={t("title")} closeLabel={t("close")} help={null}
      footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="change-save" onClick={s.save}>{t(`win.${kind}.save`)}</Button>}>
      <div className={styles.form}>
        <p className={styles.note}>{t(`win.${kind}.line`)}</p>
        {who && <p className={styles.who} dir="ltr">{who}</p>}
        {!who && <Input label={t("win.email")} type="email" inputMode="email" autoComplete="off" dir="ltr" touch={touch} maxLength={254}
          value={s.email} onChange={(e) => s.setEmail(e.target.value)} />}
        <Input label={t("reason")} touch={touch} maxLength={500} value={s.reason} onChange={(e) => s.setReason(e.target.value)} dir="auto" />
        <Reveal show={!!s.problem} gap={0}><p className={styles.error} role="alert">{s.problem ? t(s.problem) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}
