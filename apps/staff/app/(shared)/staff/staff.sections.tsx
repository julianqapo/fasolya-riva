// apps/staff/app/(shared)/staff/staff.sections.tsx — the Staff page's parts and windows, the same in every layout: the
// filter tiles on the header band, the team, the picked person with what they may do, and the windows (a person, their
// permissions). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, Crown, KeyRound, Pencil, ShieldCheck, Trash2, TriangleAlert, UserPlus, UserRound, Users } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { Permission } from "@fasolya/services/staff";
import { GROUPS, errorKey, type StaffState } from "./staff.logic.ts";
import styles from "./staff.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: StaffState; touch: boolean };
const permName = (t: T, language: Language, p: Permission) => pickText(p.name, language) || t(`perm.${p.code}`);

export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "active", "off"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="staff-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The team, the owner first. */
export function TeamList({ t, language, s, touch }: P) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
  if (s.loading) return <div className={styles.list}>{[0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={18} />)}</div>;
  if (s.shown.length === 0) return <div className={styles.empty}><Icon icon={Users} /><p>{t(`empty.${s.filter}`)}</p></div>;
  return (
    <div className={styles.list}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((x, i) => (
          <ListRow key={x.id} index={i}>
            <button type="button" className={`${styles.row} ${s.picked === x.id ? styles.rowOn : ""} ${x.isActive ? "" : styles.off}`} data-help="person"
              aria-pressed={s.picked === x.id} onClick={() => s.pick(x.id)}>
              <span className={`${styles.avatar} ${x.isOwner ? styles.owner : ""}`}><Icon icon={x.isOwner ? Crown : UserRound} size={20} /></span>
              <span className={styles.rowText}>
                <span className={styles.name} dir="ltr">{x.username || t("owner")}</span>
                <span className={styles.meta}>{x.isOwner ? t(x.username ? "owner" : "no_pos_login") : x.isActive ? t("can_do", { n: formatNumber(x.permissions.length, language) }) : t("suspended")}</span>
              </span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

export function AddPerson({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button variant="primary" touch={touch} className={styles.grow} data-help="person-add" disabled={!s.data}
    onClick={(e) => s.open({ kind: "person", person: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={UserPlus} />{t("add")}</Button>;
}

/** The picked person: who, their state, and what they may do, by group. */
export function PersonDetail({ t, language, s, touch }: P) {
  const c = s.current;
  if (!c || !s.data) return <div className={styles.empty}><Icon icon={UserRound} /><p>{t("pick")}</p></div>;
  const held = new Set(c.permissions);
  return (
    <div className={styles.list}>
      <div className={styles.head}>
        <span className={`${styles.bigAvatar} ${c.isOwner ? styles.owner : ""}`}><Icon icon={c.isOwner ? Crown : UserRound} size={26} /></span>
        <span className={styles.rowText}>
          <span className={styles.bigName} dir="ltr">{c.username || t("owner")}</span>
          <span className={styles.meta}>{c.isOwner ? t(c.username ? "owner" : "no_pos_login") : c.isActive ? t("active") : t("suspended")}</span>
        </span>
        <Button touch={touch} data-help="person-edit" onClick={(e) => s.open({ kind: "person", person: c }, e.currentTarget.getBoundingClientRect())}>
          <Icon icon={Pencil} />{t("edit")}</Button>
      </div>
      {c.isOwner && <p className={styles.note}><Icon icon={Crown} size={16} />{t("owner_note")}</p>}
      {GROUPS.map((g) => {
        const perms = s.data!.permissions.filter((p) => g.codes.includes(p.code) && held.has(p.id));
        return (
          <section key={g.id} className={styles.group}>
            <h3 className={styles.sub}>{t(`group.${g.id}`)}</h3>
            {perms.length === 0 ? <p className={styles.hint}>{t("none")}</p>
              : <div className={styles.chips}>{perms.map((p) => <span key={p.id} className={styles.chip}><Icon icon={ShieldCheck} size={14} />{permName(t, language, p)}</span>)}</div>}
          </section>
        );
      })}
    </div>
  );
}

export function PermissionsButton({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button variant="primary" touch={touch} className={styles.grow} data-help="permissions" disabled={!s.current || s.current.isOwner}
    onClick={(e) => s.current && s.open({ kind: "permissions", person: s.current }, e.currentTarget.getBoundingClientRect())}>
    <Icon icon={KeyRound} />{t("permissions")}</Button>;
}

export function BackButton({ t, s, rtl }: Pick<P, "t" | "s"> & { rtl: boolean }) {
  return <Button className={styles.titleButton} data-help="back" onClick={s.back}><Icon icon={rtl ? ArrowRight : ArrowLeft} />{t("back")}</Button>;
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p></Reveal>;
}

export function StaffWindows({ t, language, s, touch }: P) {
  const w = s.win;
  const pw = w?.kind === "person" ? w : null;
  const perm = w?.kind === "permissions" ? w : null;
  return (
    <>
      <Modal open={!!pw} onClose={s.close} title={t(pw?.person ? "edit_title" : "add")} icon={pw?.person ? Pencil : UserPlus} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {pw?.person && !pw.person.isOwner && <Button variant="quietDanger" touch={touch} data-help="person-remove" disabled={s.busy}
            onClick={() => void s.savePerson(true)}><Icon icon={Trash2} />{t("remove")}</Button>}
          <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="person-save" onClick={() => void s.savePerson()}>
            {t(pw?.person ? "save" : "add")}</Button>
        </div>}>
        <div className={styles.form}>
          <Input label={t("field.username")} touch={touch} dir="ltr" autoComplete="off" autoCapitalize="none" maxLength={40} value={s.form.username}
            onChange={(e) => s.setForm("username", e.target.value)} />
          <Input label={t(pw?.person ? "field.new_password" : "field.password")} touch={touch} dir="ltr" type="password" autoComplete="new-password"
            maxLength={72} value={s.form.password} onChange={(e) => s.setForm("password", e.target.value)} />
          <p className={styles.hint}>{t("field.password_hint")}</p>
          {pw?.person && !pw.person.isOwner && <Switch on={s.form.isActive} label={t("field.active")} touch={touch} data-help="person-active"
            onChange={(on) => s.setForm("isActive", on)} />}
          {pw?.person && <p className={styles.hint}>{t("field.logout_hint")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
      <Modal open={!!perm} onClose={s.close} title={t("permissions")} icon={KeyRound} context={perm?.person.username ?? t("title")} closeLabel={t("close")}
        origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="permissions-save" onClick={() => void s.savePermissions()}>
          {t("save")}</Button>}>
        {perm && s.data && (
          <div className={styles.form}>
            <div className={styles.groups}>
              {GROUPS.map((g) => (
                <section key={g.id} className={styles.group}>
                  <h3 className={styles.sub}>{t(`group.${g.id}`)}</h3>
                  {s.data!.permissions.filter((p) => g.codes.includes(p.code)).map((p) => (
                    <Switch key={p.id} on={s.held.has(p.id)} label={permName(t, language, p)} touch={touch} data-help="permission"
                      onChange={(on) => s.toggle(p.id, on)} />
                  ))}
                </section>
              ))}
            </div>
            <p className={styles.hint}>{t("permissions_hint")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>
    </>
  );
}
