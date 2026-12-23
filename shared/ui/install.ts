// shared/ui/install.ts — how this browser installs the app (CLAUDE.md section 6, Install guide), for both apps' shared
// InstallGuide: first by what the browser can do (its own install event), then by which browser it is. Why that order:
// the browser's name text can lie; the install event is exact. Plain code, no React, so it is tested on its own.

/** What the install window shows. */
export type InstallCase =
  | "prompt"           // the browser's own install window (Chrome and Edge on computers, Chrome, Edge, Samsung on Android)
  | "ios-safari"       // Share → Add to Home Screen → Add
  | "ios-other"        // the same steps from Chrome, Edge or Firefox's Share on iPhone / iPad
  | "mac-safari"       // File → Add to Dock (macOS 14 or newer)
  | "mac-old"          // older Safari on a Mac: open in Chrome or Edge
  | "firefox-android"  // ⋮ → Install
  | "firefox-desktop"  // cannot install: open in Chrome or Edge
  | "in-app"           // WhatsApp, Instagram, Facebook, Telegram…: open in the phone's browser
  | "other";           // anything else: open in Chrome, Edge or Safari

export type BrowserFacts = { ua: string; touchPoints: number; hasPrompt: boolean };

/** Which case this browser is. An iPad in Safari says it is a Mac: a Mac with a touch screen is treated as an iPad
 *  (otherwise it would be told about a File menu it does not have). */
export function installCase({ ua, touchPoints, hasPrompt }: BrowserFacts): InstallCase {
  // Fasolya's own Android app is a web window too ("; wv)") but no stranger's: there the install window shows the newer Android app,
  // never "open this page in your phone's browser"
  if (androidAppVersion(ua) === null && /FBAN|FBAV|Instagram|WhatsApp|Telegram|Line\/|Snapchat|MicroMessenger|; wv\)/i.test(ua)) return "in-app";
  if (hasPrompt) return "prompt";
  const ios = /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && touchPoints > 1);
  if (ios) return /CriOS|EdgiOS|FxiOS|OPiOS/.test(ua) ? "ios-other" : "ios-safari";
  if (/Android/.test(ua) && /Firefox/.test(ua)) return "firefox-android";
  if (/Firefox/.test(ua)) return "firefox-desktop";
  if (/Macintosh/.test(ua) && /Safari/.test(ua) && !/Chrome|Chromium|Edg/.test(ua)) {
    const v = Number(/Version\/(\d+)/.exec(ua)?.[1] ?? 0);
    return v >= 17 ? "mac-safari" : "mac-old";   // Add to Dock came with Safari 17 (macOS 14)
  }
  return "other";
}

/** The version of Fasolya's own Android app this page is shown in ("1.0.0"); null in any browser. The app says so itself
 *  (apps/staff-android: MainActivity adds it to the browser's name). */
export const androidAppVersion = (ua: string): string | null => / FasolyaAndroid\/(\d{1,4}\.\d{1,2}\.\d{1,2})(?: |$)/.exec(ua)?.[1] ?? null;
export const inAndroidApp = () => typeof navigator !== "undefined" && androidAppVersion(navigator.userAgent) !== null;

/** An Android phone or tablet. Chrome on a big Android tablet asks for the computer's page and calls itself Linux: a Linux with a
 *  touch screen is taken for one. Why: tablets are who the Android app is for, and they would never see it. */
export const isAndroid = ({ ua, touchPoints }: Omit<BrowserFacts, "hasPrompt">) => /Android/.test(ua) || (/X11; Linux/.test(ua) && touchPoints > 1);

/** Opened as the installed app (Fasolya's Android app too): then nothing about installing is shown. */
export function isStandalone(): boolean {
  if (typeof window === "undefined") return false;
  return inAndroidApp() || window.matchMedia?.("(display-mode: standalone)").matches || (navigator as { standalone?: boolean }).standalone === true;
}

/** "Not now" hides the banner for 30 days on this device; the menu item stays. */
export const BANNER_KEY = "install:not-now";
export const SNOOZE_MS = 30 * 24 * 60 * 60 * 1000;
export const snoozed = (savedAt: string | null, now = Date.now()) => savedAt !== null && now - Number(savedAt) < SNOOZE_MS;

/** Where this device keeps the "Notifications" setting once the person said no (CLAUDE.md section 8): a site can never ask
 *  again, so the push switch names the one place to change it (shared words push.blocked.<place>). On an iPhone or iPad
 *  push works only in the installed app, so a block there is always in the phone's Settings. */
export type BlockedPlace = "ios" | "mac-app" | "safari" | "android-app" | "bar";
export function blockedPlace({ ua, touchPoints }: Omit<BrowserFacts, "hasPrompt">, standalone: boolean): BlockedPlace {
  if (/iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && touchPoints > 1)) return "ios";
  const safari = /Macintosh/.test(ua) && /Safari/.test(ua) && !/Chrome|Chromium|Edg|Firefox/.test(ua);
  if (safari) return standalone ? "mac-app" : "safari";
  if (/Android/.test(ua) && standalone) return "android-app";
  return "bar";   // Chrome, Edge, Firefox, Samsung: the icon at the left end of the address bar
}
/** The same, for this browser now (null before the page runs in a browser). */
export const blockedPlaceHere = (): BlockedPlace | null => typeof navigator === "undefined" ? null
  : blockedPlace({ ua: navigator.userAgent, touchPoints: navigator.maxTouchPoints ?? 0 }, isStandalone());
