// apps/website/app/[lang]/layout.tsx — fasolya.com in English, Syriac and Kurdish: /en/, /syr/, /ku/ (Arabic is fasolya.com
// itself, (ar)/layout.tsx). Each is built as its own page of plain HTML in its own words, so Google finds each one.
import type { ReactNode } from "react";
import type { Language } from "@fasolya/ui/i18n";
import { SiteRoot } from "../root.tsx";
import { siteMetadata, siteViewport, SITE_LANGUAGES } from "../site.ts";

export const viewport = siteViewport;

type Params = { params: Promise<{ lang: string }> };

export const dynamicParams = false;   // any other folder name is "page not found", never an empty page
export const generateStaticParams = () => SITE_LANGUAGES.filter((l) => l !== "ar").map((lang) => ({ lang }));
export async function generateMetadata({ params }: Params) { return siteMetadata((await params).lang as Language); }

export default async function LanguageRoot({ params, children }: Params & { children: ReactNode }) {
  return <SiteRoot lang={(await params).lang as Language}>{children}</SiteRoot>;
}
