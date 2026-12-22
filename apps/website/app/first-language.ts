// apps/website/app/first-language.ts — the script at the top of fasolya.com/ (the Arabic address) that sends a visitor to
// their own language's address before the page is drawn: the language they chose before on this browser, or, on a first
// visit, their device's own language when the site has it (owner, 2026-12-12; shared/ui/i18n.ts, deviceLanguage). Nothing is
// remembered for them: only their own choice in the language window is. Search engines are never sent anywhere: Google
// reads every language at its own address (sitemap, hreflang), and sending its crawler (an English browser) from / to /en/
// would leave the Arabic page unread. Example: an owner in Toronto with an English phone opens fasolya.com and lands on
// fasolya.com/en/; a Kurdish phone in Erbil lands on fasolya.com/ku/.
import { STORAGE } from "@fasolya/ui/boot";
import { DEVICE_LANGUAGES } from "@fasolya/ui/i18n";

// The part after # goes along, so a link to a window (fasolya.com/#download) still opens it in the visitor's language.
/** Crawlers and link previews, by their own names: never sent to another address. */
export const BOTS = "bot|crawl|spider|slurp|facebookexternalhit|whatsapp|telegram|preview|lighthouse";

/** `site`: the languages the site has an address for (site.ts: SITE_LANGUAGES), passed in so this file stays free of the
 *  site's words. */
export function firstLanguageScript(site: readonly string[]): string {
  const langs = JSON.stringify(site), m = JSON.stringify(DEVICE_LANGUAGES);
  return `(function(){try{var l=null,s=localStorage.getItem(${JSON.stringify(STORAGE.language)});` +
    `if(s){l=s}else if(!new RegExp(${JSON.stringify(BOTS)},"i").test(navigator.userAgent||"")){` +
    `var m=${m},n=navigator.languages||[navigator.language||""];` +
    `for(var i=0;i<n.length;i++){var k=m[String(n[i]).toLowerCase().split(/[-_]/)[0]];if(k){l=k;break}}}` +
    `if(l&&l!=="ar"&&${langs}.indexOf(l)>=0)location.replace("/"+l+"/"+location.hash)}catch(e){}})()`;
}
