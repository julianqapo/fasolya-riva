// apps/customer/app/[slug]/[slug].sections.tsx — a place's page's own parts: what shows while it loads, for a link no
// place has, a closed place or a type not open in the app yet, the pin star, a visitor's Sign in, and "Sign in to order" (a visitor's Add).
// Props in, callbacks out.
import { LogIn, Store } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { AnimatePresence, m } from "motion/react";
import { Modal } from "@fasolya/ui/components/Modal";
import type { Language } from "@fasolya/ui/i18n";
import { Empty, Loading, PageFailure, PinStar } from "../ui.tsx";
import type { Seat } from "@fasolya/services/customer";
import type { T } from "../customer-shell.tsx";
import type { PlacePageState } from "./[slug].logic.ts";
import ui from "../ui.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: PlacePageState; seat: Seat | null };

/** null when the menu can show; else the message in its place. */
export function Status({ t, s }: { t: T; s: PlacePageState }) {
  const p = s.o.place;
  if (s.o.loadError && !p) return <PageFailure text={t(s.o.loadError)} onRetry={s.o.retry} t={t} />;
  if (p === undefined) return <Loading t={t} />;
  if (p === null) return <Empty icon={Store} title={t("none.title")} line={t("none.line")} />;
  if (p.isClosed) return <Empty icon={Store} title={t("closed.title")} line={t("closed.line")} />;
  if (!s.supported) return <Empty icon={Store} title={t("soon.title")} line={t("soon.line")} />;
  return null;
}

/** A visitor's Sign in, before scan, the bell and the "?" (owner, 2026-12-20: "sign in somewhere, out of the way"): it
 *  opens the login, which comes back to this place. Gone for a customer who is signed in. */
export function SignInButton({ t, s }: { t: T; s: PlacePageState }) {
  return (
    <AnimatePresence initial={false}>
      {s.visitor && <m.span key="sign-in" style={{ display: "inline-flex" }} initial={{ opacity: 0, scale: 0.9 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.9 }}>
        <Button variant="primary" data-help="sign-in" onClick={s.goSignIn}>{t("sign_in.go")}</Button></m.span>}
    </AnimatePresence>
  );
}

export function Star({ t, s }: { t: T; s: PlacePageState }) {
  return <PinStar on={s.pinned} onPin={() => void s.pin()} t={t} />;
}

/** A visitor tapped Add (owner, 2026-12-11): the whole menu is theirs to look at, but ordering needs an account. Sign in
 *  opens the login and comes back to this menu; Not now leaves them looking. Nothing went into a basket. */
export function SignInWindow({ t, s }: { t: T; s: PlacePageState }) {
  return (
    <Modal open={s.askSignIn} onClose={s.closeSignIn} title={t("sign_in.title")} icon={LogIn} context={s.o.place?.name ?? ""} closeLabel={t("close")}
      help={null}
      footer={<><Button touch data-help="obvious" onClick={s.closeSignIn}>{t("not_now")}</Button>
        <Button touch variant="primary" data-help="sign-in" onClick={s.goSignIn}>{t("sign_in.go")}</Button></>}>
      <div className={ui.form}>
        <p className={ui.flush}>{t("sign_in.line")}</p>
        <p className={`${ui.sub} ${ui.flush}`}>{t("sign_in.back")}</p>
      </div>
    </Modal>
  );
}
