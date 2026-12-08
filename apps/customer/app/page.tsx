"use client";
// apps/customer/app/page.tsx — go.fasolya.com: Places, the customer app's home (app/places/); a device that is not
// signed in goes to the login page first (the guard, gate.tsx). Entry only: picks the view for the screen and wires the
// logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { usePlaces } from "./places/places.logic.ts";
import { PlacesDesktop } from "./places/places.view.desktop.tsx";
import { PlacesTablet } from "./places/places.view.tablet.tsx";
import { PlacesPhone } from "./places/places.view.phone.tsx";
import { useNow } from "./now.logic.ts";
import { SignedIn } from "./gate.tsx";
import { withFrame } from "./frame.ts";
import en from "./places/i18n/en.json";
import ar from "./places/i18n/ar.json";
import syr from "./places/i18n/syr.json";
import ku from "./places/i18n/ku.json";

const WORDS = withFrame({ en, ar, syr, ku });

export default function Home() { return <SignedIn><Places /></SignedIn>; }

function Places() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = usePlaces(t);
  const now = useNow();
  // the page's own name as its title, never a greeting (owner, 2026-12-07, unslop pass: "Good evening, julian" said nothing
  // about where the customer is; every other tab is titled by its name)
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, s, now };
  return layout === "phone" ? <PlacesPhone {...props} /> : layout === "tablet" ? <PlacesTablet {...props} /> : <PlacesDesktop {...props} />;
}
