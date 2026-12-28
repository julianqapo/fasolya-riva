// apps/website/app/(ar)/layout.tsx — fasolya.com itself, in Arabic, the apps' default language (site.ts). The group
// (ar) is not part of the address; it only gives "/" its own root, beside /en/, /syr/ and /ku/ ([lang]/layout.tsx).
import type { ReactNode } from "react";
import { SiteRoot } from "../root.tsx";
import { siteMetadata, siteViewport } from "../site.ts";

export const metadata = siteMetadata("ar");
export const viewport = siteViewport;

export default function ArabicRoot({ children }: { children: ReactNode }) {
  return <SiteRoot lang="ar">{children}</SiteRoot>;
}
