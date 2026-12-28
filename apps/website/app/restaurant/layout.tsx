// apps/website/app/restaurant/layout.tsx — fasolya.com/restaurant/, in Arabic: the same page as fasolya.com while
// restaurants are the only type, so it names fasolya.com as the one to show (canonical). Why: two addresses with the same
// words split their place in Google's results between them.
import type { ReactNode } from "react";
import { SiteRoot } from "../root.tsx";
import { siteMetadata, siteViewport } from "../site.ts";

export const metadata = siteMetadata("ar");
export const viewport = siteViewport;

export default function RestaurantRoot({ children }: { children: ReactNode }) {
  return <SiteRoot lang="ar">{children}</SiteRoot>;
}
