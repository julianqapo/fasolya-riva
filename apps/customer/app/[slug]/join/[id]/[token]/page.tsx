"use client";
// apps/customer/app/[slug]/join/[id]/[token]/page.tsx — what a table's QR code opens: go.fasolya.com/<slug>/join/<bill>/
// <code>. A device not signed in goes to the login page and back here (gate.tsx). Entry only.
import { use } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useJoin } from "./[token].logic.ts";
import { JoinDesktop } from "./[token].view.desktop.tsx";
import { JoinTablet } from "./[token].view.tablet.tsx";
import { JoinPhone } from "./[token].view.phone.tsx";
import { SignedIn } from "../../../../gate.tsx";
import { withFrame } from "../../../../frame.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withFrame({ en, ar, syr, ku });

export default function JoinPage({ params }: { params: Promise<{ slug: string; id: string; token: string }> }) {
  const p = use(params);
  return <SignedIn><Join slug={decodeURIComponent(p.slug).toLowerCase()} id={Number(p.id)} token={p.token} /></SignedIn>;
}

function Join({ slug, id, token }: { slug: string; id: number; token: string }) {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useJoin(slug, id, token);
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <JoinPhone {...props} /> : layout === "tablet" ? <JoinTablet {...props} /> : <JoinDesktop {...props} />;
}
