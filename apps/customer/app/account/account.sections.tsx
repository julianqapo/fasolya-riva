// apps/customer/app/account/account.sections.tsx — Account's parts, as the Fresh layout draws them: the profile card
// (picture, name, email), Choices (theme, language, notifications on this device, install) in the first column, For orders (phones, addresses, debts to confirm, blocked
// people and chat on or off), Sign-in (Face ID and fingerprint, the email: PASSKEY SIGN-UP RULE) and Your data (delete my
// account, log out) in the second (side by side where the page is wide, one under the other elsewhere), and the window each
// row opens (the shared Modal); Debts opens Pay for a confirmed debt the place takes online (0319). Props in, callbacks out; no data access.
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useRef } from "react";
import { BellRing, Check, ChevronRight, ImagePlus, ChevronLeft, Download, Globe, Mail, MailCheck, MapPin, MessageCircle, Phone, ScanFace, Sun, Trash2, UserRound, Wallet, LogOut } from "lucide-react";
import { Button, Failure } from "../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Checkbox } from "@fasolya/ui/components/Checkbox";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { PhotoEditor } from "@fasolya/ui/components/PhotoEditor";
import { Switch } from "@fasolya/ui/components/Switch";
import { blockedPlaceHere } from "@fasolya/ui/install";
import { LANGUAGES, type Language } from "@fasolya/ui/i18n";
import { Avatar } from "../avatar.tsx";
import { AddressFields, PhoneFields } from "../contact-parts.tsx";
import { day, money, word } from "../format.ts";
import type { T } from "../customer-shell.tsx";
import type { PayMethod } from "@fasolya/services/customer";
import type { AccountState } from "./account.logic.ts";
import { PasskeyAbout } from "../passkey-about.tsx";
import ui from "../ui.module.css";
import styles from "./account.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; photoUrl: string | null; s: AccountState };

/** The providers' own names, the same in every language (as the Bill tab's Pay online). */
const PAY_NAME: Record<PayMethod, string> = { zaincash: "ZainCash", fastpay: "FastPay", qicard: "Qi Card" };

/** A row's inside: its icon, label, value and the arrow (the button around it carries its help id). */
function RowBody({ icon, label, value, danger, rtl, flip }: { icon?: typeof Phone; label: string; value?: string; danger?: boolean; rtl: boolean; flip?: boolean }) {
  return (
    <>{icon && <Icon icon={icon} size={18} flip={flip} />}<span className={ui.grow}>{label}</span>{value && <span className={`${ui.sub} ${styles.rowValue}`}>{value}</span>}
      {!danger && <span className={ui.sub}><Icon icon={rtl ? ChevronLeft : ChevronRight} size={16} /></span>}</>
  );
}

export function AccountBody({ t, rtl, lang, photoUrl, s }: ViewProps) {
  const me = s.me;
  if (!me) return null;
  const themeValue = s.theme === "automatic" ? "auto" : (s.themes.find((x) => x.id === s.theme)?.scheme ?? "auto");
  return (
    // a list of settings: on a phone too short for every row (360×600) the rows scroll inside, the page never does.
    // Phone: the profile row, then each group's title over its rows. Larger: each group a card with its title inside,
    // placed by account.module.css for the room there is.
    <div className={`${styles.page} ${ui.list} ${ui.cards}`}>
      {/* the profile card: picture, name, email, and its two jobs as two plain buttons (owner, 2026-12-20: "just make it
          change photo, change name, two buttons"); before, the card opened Your photo and the name hid in a row inside it */}
      <div className={`${ui.inset} ${styles.profile}`}>
        <div className={styles.me}>
          <div className={styles.meTop}>
            <Avatar profile={me} url={photoUrl} size="big" />
            <div className={`${ui.grow} ${styles.who}`}><b>{me.name || t("add_name")}</b>
              {/* the nickname in view, with who sees it (owner, 2026-12-20: "they must know this will appear on chat") */}
              {/* same size as the email under it; "Nickname: Lana" in bold so the eye stops on it */}
              <div className={ui.sub}>{me.nickname ? <><b className={styles.nick}>{t("nickname_is", { n: me.nickname })}</b> · {t("nickname_seen")}</> : t("no_nickname")}</div>
              <div className={ui.sub}>{me.email ? <bdi dir="ltr">{me.email}</bdi> : t("signed_in_face_id")}</div></div>
          </div>
          <div className={styles.acts}>
            <Button touch data-help="profile" onClick={() => s.open("profile")}>{t("change_photo")}</Button>
            <Button touch data-help="name" onClick={() => s.open("name")}>{t("change_name")}</Button>
          </div>
        </div>
      </div>
      <div className={styles.groups}>
        <section className={`${styles.group} ${styles.choices}`}>
          <h2 className={ui.area}>{t("choices")}</h2>
          <div className={`${ui.inset} ${styles.rows}`}>
            <div className={`${ui.row} ${styles.themeRow}`}><Icon icon={Sun} size={18} /><span className={ui.grow}>{t("theme")}</span>
              <Choice label={t("theme")} hideLabel segmented value={themeValue} data-help="theme"
                onPick={(v) => s.setTheme(v === "auto" ? "automatic" : (s.themes.find((x) => x.scheme === v)?.id ?? "automatic"))}
                options={[{ id: "light", label: t("light") }, { id: "dark", label: t("dark") }, { id: "auto", label: t("auto") }]} />
            </div>
            <button type="button" className={ui.row} data-help="language" onClick={() => s.open("language")}><RowBody icon={Globe} label={t("language")} value={LANGUAGES[lang].name} rtl={rtl} /></button>
            {/* notifications on this device: an order ready or cancelled, a debt to confirm (CLAUDE.md section 8); on an iPhone or
                iPad in the browser the switch opens the install guide first (push works only in the app from the home screen) */}
            <div className={ui.row}><Icon icon={BellRing} size={18} />
              <div className={ui.grow}>{t("push.label")}<div className={ui.sub}>{t(s.push.state === "off" || s.push.state === "loading" ? "push.customer_line"
                : s.push.state === "blocked" ? `push.blocked.${blockedPlaceHere() ?? "bar"}` : `push.hint.${s.push.state}`)}</div>
                <Reveal show={!!s.push.problem && s.push.state !== "blocked"}><div className={ui.err} role="alert">{s.push.problem ? t(`error.${s.push.problem}`) : ""}</div></Reveal></div>
              <Switch data-help="push" on={s.push.state === "on"} label={t("push.label")} hideLabel touch
                disabled={s.push.busy || s.push.state === "unsupported" || s.push.state === "blocked" || s.push.state === "loading"}
                onChange={(on) => (s.push.state === "needs_install" ? s.install?.open(null) : s.push.onToggle(on))} />
            </div>
            {/* hidden once the app is installed (CLAUDE.md section 6, Install guide) */}
            <Reveal show={!!s.install?.available}><button type="button" className={ui.row} data-help="install" onClick={(e) => s.install?.open(e.currentTarget.getBoundingClientRect())}><RowBody icon={Download} label={t("install")} rtl={rtl} /></button></Reveal>
          </div>
        </section>
        {/* For orders and Sign-in share one column on a wide page (account.module.css: .stack) */}
        <div className={styles.stack}>
        <section className={`${styles.group} ${styles.orders}`}>
          <h2 className={ui.area}>{t("for_orders")}</h2>
          <div className={`${ui.inset} ${styles.rows}`}>
            <button type="button" className={ui.row} data-help="phones" onClick={() => s.open("phones")}><RowBody icon={Phone} label={t("phones")} value={String(s.contacts.length)} rtl={rtl} /></button>
            <button type="button" className={ui.row} data-help="addresses" onClick={() => s.open("addresses")}><RowBody icon={MapPin} label={t("addresses")} value={s.addresses[0]?.street ?? ""} rtl={rtl} /></button>
            <button type="button" className={ui.row} data-help="debts" onClick={() => s.open("debts")}><RowBody icon={Wallet} label={t("debts")} value={String(s.openDebts.length)} rtl={rtl} /></button>
            <button type="button" className={ui.row} data-help="blocks" onClick={() => s.open("blocks")}><RowBody icon={MessageCircle} label={t("chats")} rtl={rtl} /></button>
          </div>
        </section>
        {/* how they sign in (PASSKEY SIGN-UP RULE): their passkeys, and their email or "Add email" with its reminder */}
        <section className={`${styles.group} ${styles.signin}`}>
          <h2 className={ui.area}>{t("sign_in")}</h2>
          <div className={`${ui.inset} ${styles.rows}`}>
            <Reveal show={s.passkeys !== null || s.passkeysError !== null || s.canPasskey}>
              <button type="button" className={ui.row} data-help="passkeys" onClick={() => s.open("passkeys")}>
                <RowBody icon={ScanFace} label={t("passkeys")} value={s.passkeys ? String(s.passkeys.length) : ""} rtl={rtl} /></button>
            </Reveal>
            {me.email ? <div className={ui.row}><Icon icon={Mail} size={18} /><span className={ui.grow}>{t("email")}</span><span className={`${ui.sub} ${styles.email}`}><bdi dir="ltr">{me.email}</bdi></span></div>
              : <button type="button" className={ui.row} data-help="add-email" onClick={() => s.open("email")}>
                  <Icon icon={Mail} size={18} /><div className={ui.grow}>{t("add_email")}<div className={ui.sub}>{t("add_email.hint")}</div></div>
                  <span className={ui.sub}><Icon icon={rtl ? ChevronLeft : ChevronRight} size={16} /></span></button>}
          </div>
        </section>
        </div>
        <section className={`${styles.group} ${styles.data}`}>
          <h2 className={ui.area}>{t("your_data")}</h2>
          <div className={`${ui.inset} ${styles.rows}`}>
            <button type="button" className={`${ui.row} ${styles.danger}`} data-help="delete-account" onClick={() => s.open("delete")}><RowBody icon={Trash2} label={t("delete_account")} danger rtl={rtl} /></button>
            <button type="button" className={ui.row} data-help="log-out" onClick={() => void s.logOut()}><RowBody icon={LogOut} label={t("log_out")} danger rtl={rtl} flip /></button>
          </div>
        </section>
      </div>
    </div>
  );
}

/** Every window the rows open, one at a time. */
export function AccountWindows({ t, rtl, lang, photoUrl, s }: ViewProps) {
  const file = useRef<HTMLInputElement>(null);
  const me = s.me;
  if (!me) return null;
  const err = <Reveal show={!!s.error}><p className={ui.err} role="alert">{s.error ? t(s.error, { provider: PAY_NAME[s.payMethod ?? "zaincash"] }) : ""}</p></Reveal>;   // slides in, never pops
  const close = t("close");
  return (
    <>
      <Modal open={s.win === "profile"} onClose={s.close} title={t("your_profile")} icon={UserRound} context={t("title")} closeLabel={close} help={null}
        footer={<>{me.photoChoice !== "none" && <Button touch data-help="obvious" loading={s.busy} onClick={() => void s.setPhoto("none")}>{t("remove_photo")}</Button>}
          <Button touch variant="primary" data-help="photo-choose" onClick={() => file.current?.click()}>{t("choose_photo")}</Button></>}>
        <div className={ui.form}>
        <div className={styles.photo}>
          <Avatar profile={me} url={photoUrl} size="huge" />
          <span className={ui.sub}>{t("photo_line")}</span>
          <input ref={file} type="file" accept="image/*" hidden data-help="obvious" onChange={(e) => { const f = e.target.files?.[0]; if (f) void s.pickPhoto(f); e.target.value = ""; }} />
        </div>
        {err}
        </div>
      </Modal>

      <Modal open={s.win === "photo"} onClose={s.close} title={t("photo_title")} icon={ImagePlus} context={t("your_profile")} closeLabel={close} help={null}
        back={{ label: t("your_profile"), onBack: () => s.open("profile") }} wide
        footer={<Button touch variant="primary" data-help="photo-save" loading={s.busy} disabled={!s.picked} onClick={() => void s.savePhoto()}>{t("save_photo")}</Button>}>
        <div className={ui.form}>
          {s.picked && <PhotoEditor src={s.picked.preview} w={s.picked.size.w} h={s.picked.size.h} edit={s.picked.edit} onEdit={s.editPhoto}
            touch onPick={(f) => { if (f) void s.pickPhoto(f); }} />}
          {err}
        </div>
      </Modal>

      <Modal open={s.win === "name"} onClose={s.close} title={t("name_title")} icon={UserRound} context={t("title")} closeLabel={close} help={null}
        footer={<Button touch variant="primary" data-help="obvious" loading={s.busy} onClick={() => void s.saveProfile()}>{t("save")}</Button>}>
        <div className={ui.form}>
          <Input touch label={t("name")} value={s.name} maxLength={80} onChange={(e) => s.setName(e.target.value)} />
          <Input touch label={t("nickname")} value={s.nickname} maxLength={30} onChange={(e) => s.setNickname(e.target.value)} />
          <p className={`${ui.sub} ${ui.flush}`}>{t("nickname.hint")}</p>
          {err}
        </div>
      </Modal>

      <Modal open={s.win === "language"} onClose={s.close} title={t("language")} icon={Globe} context={t("title")} closeLabel={close} help={null}>
        <div className={ui.inset}>
          {(Object.keys(LANGUAGES) as Language[]).map((l) => (
            <button key={l} type="button" className={`${ui.row} ${l === lang ? ui.sel : ""}`} data-help="obvious" onClick={() => s.setLanguage(l)}>
              <span className={ui.grow}>{LANGUAGES[l].name}</span>{l === lang && <span className={ui.sub}><Icon icon={Check} size={16} /></span>}
            </button>
          ))}
        </div>
      </Modal>

      <Modal open={s.win === "phones"} onClose={s.close} title={t("phones")} icon={Phone} context={t("title")} closeLabel={close} help={null}
        footer={<Button touch variant="primary" data-help="add-phone" loading={s.busy} onClick={() => void s.addPhone()}>{t("add_phone")}</Button>}>
        <div className={ui.form}>
        {s.listsError && !s.contacts.length && <Failure text={t(s.listsError)} code={s.listsError} onRetry={s.retryLists} t={t} />}
        {s.contacts.length > 0 && <div className={ui.inset}>
          {s.contacts.map((c) => (
            <div key={c.id} className={ui.row}><span className={ui.grow}><bdi dir="ltr">{c.phone}</bdi></span>
              <Button variant="quietDanger" data-help="obvious" onClick={() => s.removePhone(c.id)}>{t("remove")}</Button></div>
          ))}
        </div>}
        <PhoneFields t={t} c={s.fresh} />
        {err}
        </div>
      </Modal>

      <Modal open={s.win === "addresses"} onClose={s.close} title={t("addresses")} icon={MapPin} context={t("title")} closeLabel={close} help={null} wide
        footer={<Button touch variant="primary" data-help="add-address" loading={s.busy} onClick={() => void s.addAddress()}>{t("add_address")}</Button>}>
        <div className={ui.form}>
        {s.listsError && !s.addresses.length && <Failure text={t(s.listsError)} code={s.listsError} onRetry={s.retryLists} t={t} />}
        {s.addresses.length > 0 && <div className={ui.inset}>
          {s.addresses.map((a) => (
            <div key={a.id} className={ui.row}><span className={ui.grow}>{[a.street, a.unit, word(a.city, lang)].filter(Boolean).join(", ")}</span>
              <Button variant="quietDanger" data-help="obvious" onClick={() => s.removeAddress(a.id)}>{t("remove")}</Button></div>
          ))}
        </div>}
        <AddressFields t={t} lang={lang} c={s.fresh} />
        {err}
        </div>
      </Modal>

      <Modal open={s.win === "debts"} onClose={s.close} title={t("debts")} icon={Wallet} context={t("title")} closeLabel={close} help={null}>
        <div className={ui.form}>
          {s.debts.length ? <div className={ui.inset}>
            {s.debts.map((d) => (
              <div key={d.id} className={`${ui.row} ${styles.debt}`}>
                <div className={ui.grow}>{d.placeName}<div className={ui.sub}>{money(d.amount, d.currency, lang)} · {t(`debt.${d.status}`)}</div>
                  {d.status === "confirmed" && <div className={ui.sub}>{d.stillOwed > 0 ? t("debt.still_owed", { amount: money(d.stillOwed, d.currency, lang) }) : t("debt.paid")}</div>}</div>
                {d.status === "pending" && <>
                  <Button data-help="deny-debt" onClick={() => s.answerDebt(d, false)}>{t("deny")}</Button>
                  <Button variant="primary" data-help="confirm-debt" onClick={() => s.answerDebt(d, true)}>{t("confirm")}</Button>
                </>}
                {d.status === "confirmed" && d.stillOwed > 0 && d.payMethods.length > 0 &&
                  <Button variant="primary" data-help="pay-debt" onClick={() => s.openPayDebt(d)}>{t("debt.pay")}</Button>}
              </div>
            ))}
          </div> : s.listsError ? <Failure text={t(s.listsError)} code={s.listsError} onRetry={s.retryLists} t={t} /> : <p className={`${ui.sub} ${ui.flush}`}>{t("no_debts")}</p>}
          {err}
        </div>
      </Modal>

      <Modal open={s.win === "payDebt"} onClose={s.close} title={t("debt_pay.title")} icon={Wallet} context={s.paying?.placeName ?? t("debts")} closeLabel={close}
        help={null} back={{ label: t("debts"), onBack: () => s.open("debts") }}
        footer={<Button touch variant="primary" data-help="pay-debt-go" loading={s.busy} onClick={() => void s.payDebt()}>{t("debt_pay.go", { name: PAY_NAME[s.payMethod ?? "zaincash"] })}</Button>}>
        {s.paying && <div className={ui.form}>
          {s.paying.payMethods.length > 1 && <Choice label={t("debt_pay.with")} value={s.payMethod ?? "zaincash"} data-help="pay-debt-method" fill touch
            onPick={(v) => s.setPayForm({ method: v as PayMethod })} options={s.paying.payMethods.map((m) => ({ id: m, label: PAY_NAME[m] }))} />}
          <Choice label={t("debt_pay.how_much")} value={s.payForm.all ? "all" : "part"} data-help="pay-debt-how" fill touch onPick={(v) => s.setPayForm({ all: v === "all" })}
            options={[{ id: "all", label: t("debt_pay.all") }, { id: "part", label: t("debt_pay.part") }]} />
          <Reveal show={s.payForm.all} gap={0}>
            <div className={ui.row}><b className={ui.grow}>{t("debt_pay.all_line")}</b><b className={ui.amt}>{money(s.paying.stillOwed, s.paying.currency, lang)}</b></div>
          </Reveal>
          <Reveal show={!s.payForm.all} gap={0}>
            <Input label={t("debt_pay.amount", { max: money(s.paying.stillOwed, s.paying.currency, lang) })} touch inputMode="numeric" dir="ltr" value={s.payForm.amount}
              onChange={(e) => s.setPayForm({ amount: e.target.value })} />
          </Reveal>
          <p className={ui.sub}>{t("debt_pay.note", { name: PAY_NAME[s.payMethod ?? "zaincash"] })}</p>
          {err}
        </div>}
      </Modal>

      <Modal open={s.win === "blocks"} onClose={s.close} title={t("chats")} icon={MessageCircle} context={t("title")} closeLabel={close} help={null}>
        <div className={ui.form}>
          {me && <div className={ui.inset}>
            <div className={ui.row}>
              <div className={ui.grow}>{t("chat_on")}<div className={ui.sub}>{t(me.enableChat ? "chat_on.hint_on" : "chat_on.hint_off")}</div></div>
              <Switch data-help="chat-switch" on={me.enableChat} label={t("chat_on")} hideLabel disabled={s.busy} touch
                onChange={(on) => void s.setChat(on)} />
            </div>
          </div>}
          <h2 className={`${ui.area} ${ui.flush}`}>{t("blocked")}</h2>
          {s.blocks.length ? <div className={ui.inset}>
            {s.blocks.map((b) => (
              <div key={b.id} className={ui.row}><span className={ui.grow}>{b.nickname}</span>
                <Button data-help="obvious" onClick={() => s.unblock(b.id)}>{t("unblock")}</Button></div>
            ))}
          </div> : s.listsError ? <Failure text={t(s.listsError)} code={s.listsError} onRetry={s.retryLists} t={t} /> : <p className={`${ui.sub} ${ui.flush}`}>{t("no_blocks")}</p>}
          {err}
        </div>
      </Modal>

      <Modal open={s.win === "passkeys"} onClose={s.close} title={t("passkeys")} icon={ScanFace} context={t("title")} closeLabel={close} help={null}
        footer={s.canPasskey && s.passkeys !== null ? <Button touch variant="primary" data-help="add-passkey" loading={s.busy} onClick={() => void s.addPasskey()}>{t("add_passkey")}</Button> : undefined}>
        <div className={ui.form}>
          {s.passkeysError && s.passkeys === null ? <Failure text={t(s.passkeysError)} code={s.passkeysError} onRetry={s.retryPasskeys} t={t} />
            : s.passkeys === null ? <p className={`${ui.sub} ${ui.flush}`}>{t("error.PASSKEY_UNAVAILABLE")}</p>
            : s.passkeys.length ? <div className={ui.inset}>
              {s.passkeys.map((k) => (
                <div key={k.id} className={ui.row}><Icon icon={ScanFace} size={18} />
                  <div className={ui.grow}>{k.name ?? t("passkey")}
                    <div className={ui.sub}>{t("passkey.added", { d: day(k.createdAt, lang) })}{k.lastUsedAt ? ` · ${t("passkey.used", { d: day(k.lastUsedAt, lang) })}` : ""}</div></div>
                  <Button variant="quietDanger" data-help="obvious" onClick={() => s.removePasskey(k.id)}>{t("remove")}</Button></div>
              ))}
            </div> : <p className={`${ui.sub} ${ui.flush}`}>{t("no_passkeys")}</p>}
          {!s.canPasskey && <p className={`${ui.sub} ${ui.flush}`}>{t("passkey.cant_add")}</p>}
          <PasskeyAbout t={t} context={t("passkeys")} inWindow />
          {err}
        </div>
      </Modal>

      <Modal open={s.win === "email"} onClose={s.close} title={t("add_email")} icon={Mail} context={t("title")} closeLabel={close} help={null}
        footer={s.emailStep === "email"
          ? <Button touch variant="primary" data-help="send-email-code" loading={s.busy} onClick={() => void s.sendEmailCode()}>{t("send_code")}</Button>
          : <><Button touch data-help="obvious" disabled={s.busy} onClick={s.emailAgain}>{t("other_email")}</Button>
              <Button touch variant="primary" data-help="confirm-email" loading={s.busy} onClick={() => void s.confirmEmail()}>{t("add_email")}</Button></>}>
        <div className={ui.form}>
          {/* the address, then its code: each step slides in and out (STRICT SCREEN RULES 8) */}
          <Reveal show={s.emailStep === "email"}>
            <div className={ui.form}>
              <Input touch type="email" autoComplete="email" inputMode="email" autoCapitalize="none" spellCheck={false} dir="ltr" label={t("email")}
                value={s.newEmail} onChange={(e) => s.setNewEmail(e.currentTarget.value)} />
              <p className={`${ui.sub} ${ui.flush}`}>{t("email.line")}</p>
            </div>
          </Reveal>
          <Reveal show={s.emailStep === "code"}>
            <div className={ui.form}>
              <p className={`${ui.sub} ${ui.flush} ${styles.sentLine}`}><Icon icon={MailCheck} size={16} /><span>{t("code_sent")} <b><bdi dir="ltr">{s.newEmail.trim()}</bdi></b></span></p>
              <Input touch label={t("code")} inputMode="numeric" autoComplete="one-time-code" dir="ltr" maxLength={6}
                value={s.emailCode} onChange={(e) => s.setEmailCode(e.currentTarget.value)} />
            </div>
          </Reveal>
          {err}
        </div>
      </Modal>

      <Modal open={s.win === "delete"} onClose={s.close} title={t("delete_account")} icon={Trash2} tone="danger" context={t("title")} closeLabel={close} help={null}
        footer={<><Button touch data-help="obvious" onClick={s.close}>{t("keep_account")}</Button>
          <Button touch variant="danger" data-help="delete-account" loading={s.busy} disabled={!s.canDelete} onClick={() => void s.deleteAccount()}>{t("delete")}</Button></>}>
        <div className={ui.form}>
          <b>{t("cannot_undo")}</b>
          <ol className={ui.steps}><li>{t("delete.1")}</li><li>{t("delete.2")}</li><li>{t("delete.3")}</li></ol>
          {/* owner, 2026-12-08: Delete works only once the account's own email is typed and "I understand" is ticked */}
          <div>
            {/* an account made with Face ID and no email yet types the Delete button's word instead (delete-confirm.ts: confirmWord) */}
            <Input touch type={me.email ? "email" : "text"} autoComplete="off" autoCapitalize="none" spellCheck={false} dir={me.email ? "ltr" : undefined}
              label={me.email ? t("delete.email") : t("delete.word", { word: t("delete") })}
              value={s.deleteEmail} onChange={(e) => s.setDeleteEmail(e.currentTarget.value)}
              onFocus={() => s.setDeleteTyping(true)} onBlur={() => s.setDeleteTyping(false)} />
            <Reveal show={s.deleteEmailWrong}><p className={ui.err} role="alert">{t(me.email ? "delete.email_wrong" : "delete.word_wrong")}</p></Reveal>
          </div>
          <Checkbox touch data-help="delete-sure" label={t("delete.sure")} checked={s.deleteSure} onChange={s.setDeleteSure} />
          {err}
        </div>
      </Modal>
    </>
  );
}
