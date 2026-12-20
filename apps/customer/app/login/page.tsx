"use client";
// apps/customer/app/login/page.tsx — the customer's login and sign-up (go.fasolya.com/login): Face ID or a fingerprint
// (PASSKEY SIGN-UP RULE), or their email and a 6-digit code (EMAIL CODE LOGIN RULE), then, the first time, their name. Entry only: picks the view for the screen and wires
// the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useLogin } from "./login.logic.ts";
import { LoginDesktop } from "./login.view.desktop.tsx";
import { LoginTablet } from "./login.view.tablet.tsx";
import { LoginPhone } from "./login.view.phone.tsx";
import { withFrame } from "../frame.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

// with the app dictionary: the Face ID link and its window (passkey-about.tsx) take their words from it
const WORDS = withFrame({ en, ar, syr, ku });

export default function LoginPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useLogin();
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <LoginPhone {...props} /> : layout === "tablet" ? <LoginTablet {...props} /> : <LoginDesktop {...props} />;
}
