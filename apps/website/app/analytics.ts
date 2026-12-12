// apps/website/app/analytics.ts — Google Analytics on fasolya.com: how many people visit, from which country and device,
// and in which language (owner, 2026-12-12). Only the product website: the staff and customer apps hold business data and
// load nothing from Google. It counts only on the live address, so a page opened on this computer (localhost:3300) or on a
// Vercel preview adds nothing. Why: otherwise every check while building the site would be counted as a visitor.
// The consent lines: Fasolya runs no ads, so Google may never use a visit for ads; and a visitor in the EU, the UK or
// Switzerland, where the law asks before a counting cookie, is counted without one (Google's consent mode), so the site
// needs no cookie banner. Example: a Kurdish owner in Germany opens fasolya.com/ku/; the visit is counted, and nothing is
// kept on their phone. Visitors read all of this in the Privacy window (fasolya.com/#privacy): a change here changes its
// words (restaurant/i18n, privacy.count.*) in the same change.

/** The site's measurement ID (Google Analytics → Admin → Data streams → fasolya.com). Empty: nothing is loaded. */
export const GA_ID = "G-3V0YCHK115";   // the fasolya.com web stream (owner, 2026-12-12)

/** The one address that counts: www.fasolya.com sends everyone here (308). */
export const LIVE_HOST = "fasolya.com";

/** Where a counting cookie needs the visitor's yes first: the EU, Iceland, Liechtenstein, Norway, the UK, Switzerland. */
export const ASK_FIRST = ["AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IE", "IT", "LV", "LT",
  "LU", "MT", "NL", "PL", "PT", "RO", "SK", "SI", "ES", "SE", "IS", "LI", "NO", "GB", "CH"];

/** The <head> script: on fasolya.com only, sets the consent defaults, then loads Google's tag (async, so the page never
 *  waits for it). "" when there is no ID, so the page carries no script at all. */
export function analyticsScript(id: string = GA_ID): string {
  if (!id) return "";
  const ID = JSON.stringify(id), HOST = JSON.stringify(LIVE_HOST);
  return `(function(){if(location.hostname!==${HOST})return;` +
    `window.dataLayer=window.dataLayer||[];function gtag(){window.dataLayer.push(arguments)}window.gtag=gtag;` +
    `gtag("consent","default",{ad_storage:"denied",ad_user_data:"denied",ad_personalization:"denied"});` +
    `gtag("consent","default",{analytics_storage:"denied",region:${JSON.stringify(ASK_FIRST)}});` +
    `gtag("js",new Date());gtag("config",${ID});` +
    `var s=document.createElement("script");s.async=true;` +
    `s.src="https://www.googletagmanager.com/gtag/js?id="+encodeURIComponent(${ID});document.head.appendChild(s)})()`;
}
