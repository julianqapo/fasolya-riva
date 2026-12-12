// shared/ui/boot.ts — the tiny script that runs in <head> before the first frame is drawn: it puts the remembered
// theme, language and "Reduce animations" on <html>, so the page never flashes the wrong colors or direction (CLAUDE.md section 6: "Before
// login ... the device uses the theme it showed last"). After login the user's saved choice replaces it.
import type { ThemeList } from "./theme.ts";
import { LANGUAGES, DEFAULT_LANGUAGE, DEVICE_LANGUAGES, type Language } from "./i18n.ts";

/** Where the device remembers the last appearance and language (this browser only; the account keeps the real one). */
export const STORAGE = { appearance: "fasolya:appearance", language: "fasolya:language", reduceMotion: "fasolya:reduce-motion" } as const;

/** The remembered appearance: a theme id, or "automatic". */
export type SavedAppearance = { theme: string };

/** The script's source. It knows the app's theme ids and the right-to-left languages, and nothing else. A broken or
 *  missing memory falls back to "Automatic" and the device's own language when the app has it, else Arabic (deviceLanguage). `fixed`: the language the page's address names (fasolya.com/en/),
 *  drawn whatever this browser remembers, so a page Google reads in English never flips to Arabic. */
export function bootScript(list: ThemeList, fixed?: Language): string {
  const ids = list.themes.map((t) => t.id);
  const rtl = Object.entries(LANGUAGES).filter(([, v]) => v.dir === "rtl").map(([k]) => k);
  return `(function(){var d=document.documentElement,ids=${JSON.stringify(ids)},rtl=${JSON.stringify(rtl)},t=null,l=${JSON.stringify(DEFAULT_LANGUAGE)};` +
    `try{var a=JSON.parse(localStorage.getItem(${JSON.stringify(STORAGE.appearance)})||"null");if(a&&ids.indexOf(a.theme)>=0)t=a.theme;` +
    `var s=localStorage.getItem(${JSON.stringify(STORAGE.language)});if(s&&${JSON.stringify(Object.keys(LANGUAGES))}.indexOf(s)>=0)l=s;` +
    `else{var m=${JSON.stringify(DEVICE_LANGUAGES)},n=typeof navigator!=="undefined"?(navigator.languages||[navigator.language||""]):[];` +
    `for(var i=0;i<n.length;i++){var k=m[String(n[i]).toLowerCase().split(/[-_]/)[0]];if(k){l=k;break}}}` +
    `if(localStorage.getItem(${JSON.stringify(STORAGE.reduceMotion)})==="1")d.setAttribute("data-reduce-motion","")}catch(e){}` +
    `if(!t)t=matchMedia("(prefers-color-scheme: dark)").matches?${JSON.stringify(list.defaultDark.id)}:${JSON.stringify(list.defaultLight.id)};` +
    (fixed ? `l=${JSON.stringify(fixed)};` : "") +
    `d.setAttribute("data-theme",t);d.lang=l;d.dir=rtl.indexOf(l)>=0?"rtl":"ltr"})()`;
}
