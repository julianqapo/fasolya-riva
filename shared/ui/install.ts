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
  if (/FBAN|FBAV|Instagram|WhatsApp|Telegram|Line\/|Snapchat|MicroMessenger|; wv\)/i.test(ua)) return "in-app";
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

/** Opened as the installed app: then nothing about installing is shown. The staff app opens full screen on Android
 *  (its manifest), so both display modes count. */
export function isStandalone(): boolean {
  if (typeof window === "undefined") return false;
  return window.matchMedia?.("(display-mode: standalone), (display-mode: fullscreen)").matches || (navigator as { standalone?: boolean }).standalone === true;
}

/** "Not now" hides the banner for 30 days on this device; the menu item stays. */
export const BANNER_KEY = "install:not-now";
export const SNOOZE_MS = 30 * 24 * 60 * 60 * 1000;
export const snoozed = (savedAt: string | null, now = Date.now()) => savedAt !== null && now - Number(savedAt) < SNOOZE_MS;
