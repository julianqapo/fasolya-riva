"use client";
// apps/customer/app/account/page.tsx — go.fasolya.com/account: the customer's own details and choices. Signed out, it
// shows its own "Sign in to see …" page (gate.tsx). Entry only: picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useAccount } from "./account.logic.ts";
import { AccountDesktop } from "./account.view.desktop.tsx";
import { AccountTablet } from "./account.view.tablet.tsx";
import { AccountPhone } from "./account.view.phone.tsx";
import { SignedIn } from "../gate.tsx";
import { useSession } from "../session.tsx";
import { withFrame } from "../frame.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withFrame({ en, ar, syr, ku });

export default function AccountPage() { return <SignedIn tab="account"><Account /></SignedIn>; }

function Account() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useAccount(t);
  const { photoUrl } = useSession();
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, photoUrl, s };
  return layout === "phone" ? <AccountPhone {...props} /> : layout === "tablet" ? <AccountTablet {...props} /> : <AccountDesktop {...props} />;
}
