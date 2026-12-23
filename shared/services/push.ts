// shared/services/push.ts — push notifications on this device (CLAUDE.md section 8): whether they are on, turning them on
// or off, and keeping the device with whoever is signed in. The pages know only this interface; services.container.ts
// gives it the real one: a browser's Web Push (supabase/push.ts), sent by the cloud (PUSH RULE), or inside Fasolya's Android app
// the app's own connection to the shop PC (android-push.ts).

/** What this device can do now:
 *  unsupported    the browser has no Web Push (or the app has no push key set up);
 *  needs_install  an iPhone or iPad in the browser: push works only in the app opened from the home screen;
 *  blocked        the person said no in the browser's own question; only the browser's settings can undo it;
 *  off, on        the switch. */
export type PushState = "unsupported" | "needs_install" | "blocked" | "off" | "on";
export type PushLanguage = "en" | "ar" | "syr" | "ku";

export interface PushService {
  state(): Promise<PushState>;
  /** Asks the browser's permission, subscribes this device and saves it for the signed-in person (save_push_subscription).
   *  Errors: PUSH_STAFF_LOGIN (the Android app: only a username and password login can be given to it), PUSH_BLOCKED (said no), PUSH_UNSUPPORTED (also a browser whose push service the cloud does not know: PUSH RULE point 9), NEEDS_INSTALL, NO_PERMISSION, STAFF_INACTIVE, TIMEOUT, OFFLINE. */
  turnOn(language: PushLanguage): Promise<void>;
  /** Stops this device's notifications, in the browser and on the cloud (remove_push_subscription). */
  turnOff(): Promise<void>;
  /** Signed in with push on: saves it again, so the device follows whoever is signed in, in their language. */
  refresh(language: PushLanguage): Promise<void>;
  /** Signing out: the cloud forgets this device (nobody's notifications reach a signed-out tablet); the browser keeps its
   *  permission, so the next person who signs in gets theirs without being asked again. */
  forget(): Promise<void>;
  /** Opens the device's own page of this app's notifications, to undo a "no"; allowed there, they are on at once. Only the Android app can
   *  (a web page is not let near a device's settings), so elsewhere it is not there and the switch says where to look. */
  openSettings?(language: PushLanguage): Promise<void>;
}

/** An iPhone or iPad (an iPad in Safari says it is a Mac with a touch screen: shared/ui/install.ts). */
export const isAppleMobile = (ua: string, touchPoints: number) => /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && touchPoints > 1);

/** The VAPID public key, from base64url to the bytes the browser wants. */
export function keyBytes(base64url: string): Uint8Array {
  const b64 = (base64url + "=".repeat((4 - (base64url.length % 4)) % 4)).replace(/-/g, "+").replace(/_/g, "/");
  const raw = atob(b64);
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}
