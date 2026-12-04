"use client";
// apps/customer/app/gate.tsx — pages that need an account wrap their content in <SignedIn>. While the device's sign-in
// is still being read, Fasolya's logo shows centred, as an iPhone app's launch screen (never a blank white page: a
// customer who just scanned a QR code on a slow network took a blank page for a broken app). Then:
//   - Places (go.fasolya.com, the login's own address) sends a visitor to the login page, which sends them back (?next=);
//   - Orders, History and Account (given `tab`) show their own page saying to sign in, with Sign in, so a visitor who
//     taps a tab from a place's page sees where they are instead of being thrown onto the login.
//   - when the sign-in could not be read (no internet, no answer), every one of them says so with Try again, and reads it
//     again by itself when the internet is back: a customer who is signed in is never asked for their email again.
// A session without the name step done counts as signed out; the login page finishes that step.
// A place's own page (go.fasolya.com/<slug>) never needs it: anyone may look at a business; an account is needed only to
// order (CLAUDE.md section 1, Web addresses).
import { useEffect, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { m } from "motion/react";
import { Clock, ShoppingBag, UserRound } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { duration, easing } from "@fasolya/ui/motion";
import { useSession } from "./session.tsx";
import { CustomerShell } from "./customer-shell.tsx";
import { Button, Empty, PageFailure } from "./ui.tsx";
import { notCheckedHelp, signedOutHelp } from "./frame-help.ts";
import { withFrame } from "./frame.ts";
import ui from "./ui.module.css";

type Tab = "orders" | "history" | "account";

export function SignedIn({ children, tab }: { children: ReactNode; tab?: Tab }) {
  const { session, ready, failed, retry } = useSession();
  const router = useRouter();
  const path = usePathname();
  const ok = !!session?.profile;
  useEffect(() => { if (ready && !ok && !tab) router.replace(`/login?next=${encodeURIComponent(path)}`); }, [ready, ok, tab, router, path]);
  if (ok) return <>{children}</>;
  if (ready && tab) return <SignedOutPage tab={tab} next={path} />;
  if (failed) return <NotCheckedPage tab={tab} error={failed} onRetry={retry} />;
  return <Splash />;   // still reading the sign-in, or on its way to the login page
}

/** Fasolya's logo on the page colour; it fades in only after 150ms, so a quick check never flashes it. Also while a place's type
 *  is read, before its table page is drawn ([slug]/(restaurant)/layout.tsx). */
export function Splash() {
  return (
    <m.div className={ui.splash} initial={{ opacity: 0, scale: 0.96 }} animate={{ opacity: 1, scale: 1 }}
      transition={{ delay: 0.15, duration: duration.base / 1000, ease: easing.out }} aria-busy>
      <i><AppLogo /></i>
    </m.div>
  );
}

const WORDS = withFrame({ en: {}, ar: {}, syr: {}, ku: {} });
const ICONS = { orders: ShoppingBag, history: Clock, account: UserRound };

/** Orders, History or Account for a visitor who is not signed in: the tab's own title, why it is empty, and Sign in. */
function SignedOutPage({ tab, next }: { tab: Tab; next: string }) {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const router = useRouter();
  return (
    <CustomerShell t={t} rtl={LANGUAGES[language].dir === "rtl"} layout={layout} help={signedOutHelp} title={t(`tab.${tab}`)}
      subtitle={t("signed_out.sub")}>
      <Empty icon={ICONS[tab]} title={t(`signed_out.${tab}`)} line={t("signed_out.line")}
        action={<Button touch variant="primary" data-help="sign-in" onClick={() => router.push(`/login?next=${encodeURIComponent(next)}`)}>{t("sign_in")}</Button>} />
    </CustomerShell>
  );
}

/** The sign-in could not be read: the tab's own title, what happened, and Try again. */
function NotCheckedPage({ tab, error, onRetry }: { tab?: Tab; error: string; onRetry: () => void }) {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  return (
    <CustomerShell t={t} rtl={LANGUAGES[language].dir === "rtl"} layout={layout} help={notCheckedHelp} title={t(`tab.${tab ?? "places"}`)}
      subtitle={t("not_checked.sub")}>
      <PageFailure text={t(error)} onRetry={onRetry} t={t} />
    </CustomerShell>
  );
}
