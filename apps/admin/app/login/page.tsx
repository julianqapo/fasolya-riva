"use client";
// apps/admin/app/login/page.tsx — the admin login (admin.fasolya.com/login): the email, then the 6-digit code sent to it
// (EMAIL CODE LOGIN RULE); only an email that is one of Fasolya's admins gets in (admin_sign_in). Entry only: picks the view
// for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useLogin } from "./login.logic.ts";
import { LoginDesktop } from "./login.view.desktop.tsx";
import { LoginTablet } from "./login.view.tablet.tsx";
import { LoginPhone } from "./login.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function LoginPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useLogin();
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <LoginPhone {...props} /> : layout === "tablet" ? <LoginTablet {...props} /> : <LoginDesktop {...props} />;
}
