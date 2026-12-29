// apps/staff/app/(shared)/staff/staff.sections.tsx — the Staff page's parts and windows, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): + Person at the end of the top bar; the team as one rounded list (the
// owner first, a switched-off login faded with "Off"); "5 people · 4 can log in" under it; the chosen person in the detail
// column ("Can log in" and what they may do, each a switch saved at once; Remove and Edit); and the windows (add or edit a
// person, remove one). Props in, callbacks out; no data access.
import { Fragment } from "react";
import { AnimatePresence } from "motion/react";
import { ChevronLeft, ChevronRight, Pencil, Plus, Trash2, TriangleAlert, UserMinus, UserPlus, Users } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { PasswordRules } from "@fasolya/ui/components/PasswordRules";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { Permission, StaffMember } from "@fasolya/services/staff";
import { GROUPS, errorKey, type StaffState } from "./staff.logic.ts";
import styles from "./staff.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { useTapKey } from "@fasolya/ui/allowed";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: StaffState; touch: boolean };
/** Permissions whose words depend on the business type: the database's one name says "tables and rooms" for every type,
 *  so the page has its own, picked by type (perm.manage_places.named.restaurant: "Manage tables"; owner, 2026-12-07). */
const TYPED = new Set(["manage_places"]);
const permName = (t: T, language: Language, p: Permission) =>
  TYPED.has(p.code) ? t(`perm.${p.code}.named`) : pickText(p.name, language) || t(`perm.${p.code}`);
const nameOf = (t: T, x: StaffMember) => x.username || t("owner");
// the two letters in the round badge: the username's first two, upper case
const initials = (t: T, x: StaffMember) => nameOf(t, x).slice(0, 2).toUpperCase();

/** + Person: small, at the end of the top bar (the phone: under the large title). */
export function AddPerson({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="person-add" disabled={!s.data}
    onClick={(e) => s.open({ kind: "person", person: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} size={touch ? 18 : 14} />{t("add_short")}</Button>;
}

/** The team, the owner first: a badge with the initials, who they are, how many permissions; a switched-off login faded. */
export function TeamList({ t, language, s, rtl, chosen = true, touch = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean; touch?: boolean }) {
  const noStaff = useTapKey("empty.all", "person-add");
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>;
  if (!s.loading && s.shown.length === 0) return <div className={styles.empty}><Icon icon={Users} /><p>{t(noStaff)}</p></div>;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <div className={styles.inset}>
      {s.loading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((x, i) => (
          <ListRow key={x.id} index={i}>
            <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === x.id ? styles.sel : ""} ${x.isActive ? "" : styles.faded}`}
              data-help="person" aria-pressed={chosen ? s.current?.id === x.id : undefined} onClick={() => s.pick(x.id)}>
              <span className={styles.av}>{initials(t, x)}</span>
              <span className={styles.rowText}><span className={styles.name}>{x.username ? <bdi dir="ltr">{x.username}</bdi> : t("owner")}</span>
                <span className={styles.subCell}>{x.isOwner ? t("owner_all") : t("perms_n", { n: formatNumber(x.permissions.length, language) })}</span></span>
              {!x.isActive && <span className={styles.badgeOff}>{t("off")}</span>}
              <span className={styles.chev}><Icon icon={Next} size={16} /></span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Under the list: how many people, and how many of them can log in. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: formatNumber(s.shown.length, language), on: t("on_n", { n: formatNumber(s.canLogIn, language) }) })}</span></div>;
}

/** The chosen person in the detail column (on the phone, its own screen with Back): "Can log in" and what they may do,
 *  each a switch saved at once; Remove and Edit. The owner may do everything, and nobody changes that. */
export function PersonDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c || !s.data) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Users} /><p>{t("pick")}</p></div>}</aside>;
  const held = new Set(c.permissions);
  // the permissions in short titled groups, never one list of 22 (owner, 2026-12-07: STRICT SCREEN RULES 20)
  const groups = GROUPS.map((g) => ({ id: g.id, perms: s.data!.permissions.filter((p) => g.codes.includes(p.code)) })).filter((g) => g.perms.length > 0);
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={s.back} />}
        <span className={styles.headSub}>{t(c.isOwner ? "owner" : "staff_login")}{c.isActive ? "" : ` · ${t("switched_off")}`}</span>
        <b className={styles.headTitle}>{c.username ? <bdi dir="ltr">{c.username}</bdi> : t("owner")}</b>
      </div>
      <div className={styles.lines}>
        {/* what this person types to sign in: the business's link name and their username (owner, 2026-12-06) */}
        {s.slug && c.username && <div className={`${styles.line} ${styles.signIn}`}><span>{t("signs_in_with")}</span>
          <span><bdi dir="ltr">{s.slug} · {c.username}</bdi></span></div>}
        <div className={styles.line}>
          <Switch on={c.isActive} label={t("can_log_in")} touch={touch} data-help="person-active" disabled={c.isOwner || s.saving !== null}
            onChange={(on) => s.setActive(c, on)} className={styles.switchRow} />
        </div>
        {c.isOwner
          ? <><div className={styles.sec}>{t("may_do")}</div>
            <div className={styles.line}><span className={styles.subCell}>{t("owner_note")}</span></div></>
          : groups.map((g) => (
            <Fragment key={g.id}>
              <div className={styles.sec}>{t(`group.${g.id}`)}</div>
              {g.perms.map((p) => (
                <div key={p.id} className={styles.line}>
                  <Switch on={held.has(p.id)} label={permName(t, language, p)} touch={touch} data-help="permission" disabled={s.saving !== null}
                    onChange={(on) => s.setPermission(c, p.id, permName(t, language, p), on)} className={styles.switchRow} />
                </div>
              ))}
            </Fragment>
          ))}
      </div>
      {!c.isOwner && (
        <div className={styles.acts}>
          <Button variant="danger" touch={touch} data-help="person-remove" onClick={(e) => s.open({ kind: "remove", person: c }, e.currentTarget.getBoundingClientRect())}>
            {t("remove")}</Button>
          <Button touch={touch} data-help="person-edit" onClick={(e) => s.open({ kind: "person", person: c }, e.currentTarget.getBoundingClientRect())}>
            {t("edit")}</Button>
        </div>
      )}
    </aside>
  );
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p></Reveal>;
}

export function StaffWindows({ t, s, touch }: P) {
  const w = s.win;
  const pw = w?.kind === "person" ? w : null;
  const rm = w?.kind === "remove" ? w : null;
  const pwShow = useLast(pw);
  const rmShow = useLast(rm);
  return (
    <>
      <Modal help={null} open={!!pw} onClose={s.close} title={pwShow?.person ? t("edit_title", { name: nameOf(t, pwShow.person) }) : t("add")} icon={pwShow?.person ? Pencil : UserPlus}
        context={t("title")} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.savePerson()}>
          {t(pwShow?.person ? "save" : "add_person")}</Button>}>
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("field.username")} touch={touch} dir="ltr" autoComplete="off" autoCapitalize="none" maxLength={50} value={s.form.username}
              onChange={(e) => s.setForm("username", e.target.value)} />
            <Input label={t(pwShow?.person ? "field.new_password" : "field.password")} touch={touch} dir="ltr" type="password" autoComplete="new-password"
              maxLength={72} value={s.form.password}
              onChange={(e) => s.setForm("password", e.target.value)} />
          </div>
          <PasswordRules checks={s.pwChecks} />
          <p className={styles.hint}>{t(pwShow?.person ? "field.logout_hint" : "then_switch")}</p>
          {s.slug && <p className={styles.hint}>{t("signs_in_hint", { slug: s.slug })}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
      <Modal help={null} open={!!rm} onClose={s.close} tone="danger" title={rmShow ? t("remove_title", { name: nameOf(t, rmShow.person) }) : ""} icon={UserMinus}
        context={t("title")} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="person-remove-confirm" onClick={() => void s.savePerson(true)}>
          <Icon icon={Trash2} />{t("remove")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("remove_warning")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
    </>
  );
}
