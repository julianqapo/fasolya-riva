"use client";
// apps/customer/app/[slug]/(restaurant)/table/page.tsx — the table page, go.fasolya.com/<slug>/table (?tab=menu|bill|
// gifts|chat, &chat=<id>): where a customer seated at this restaurant orders, sees the bill, gifts and chats. Signed in
// only. Entry only: picks the view for the screen and wires the logic to it.
import { Suspense, use } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { SignedIn } from "../../../gate.tsx";
import { withMenu } from "../../../frame.ts";
import { useTable } from "./table.logic.ts";
import { TableDesktop } from "./table.view.desktop.tsx";
import { TableTablet } from "./table.view.tablet.tsx";
import { TablePhone } from "./table.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withMenu({ en, ar, syr, ku });

function SeatedAt({ slug }: { slug: string }) {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useTable(slug, t);
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, s };
  return layout === "phone" ? <TablePhone {...props} /> : layout === "tablet" ? <TableTablet {...props} /> : <TableDesktop {...props} />;
}

export default function TablePage({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = use(params);
  return <SignedIn><Suspense><SeatedAt slug={decodeURIComponent(slug).toLowerCase()} /></Suspense></SignedIn>;
}
