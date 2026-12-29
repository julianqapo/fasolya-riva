// shared/services/supabase/push.ts — push on this device, in the browser: the browser's own permission and Web Push
// subscription (through the app's service worker), saved on the cloud with save_push_subscription and removed with
// remove_push_subscription (both check the login; the person is taken from it, never sent). `app` says which app asks
// (ONE LOGIN TWO APPS RULE): the staff app's notifications are the business's, the customer app's the customer's own. The
// admin app saves its devices through its own functions (admin_save_push_subscription, admin_remove_push_subscription: an admin
// is no business's staff, ADMIN TABLE RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import { isAppleMobile, keyBytes, type PushService, type PushState } from "../push.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

export function supabasePush(client: SupabaseClient, app: "staff" | "customer" | "admin", publicKey: string | undefined,
  onLoginGone?: (code: string) => void): PushService {
  const supported = () => typeof window !== "undefined" && "serviceWorker" in navigator && "PushManager" in window && "Notification" in window && !!publicKey;
  const standalone = () => window.matchMedia?.("(display-mode: standalone)").matches || (navigator as { standalone?: boolean }).standalone === true;
  // the app's service worker is registered when the app starts (providers.tsx); a page waits for it at most 10 seconds
  const registration = () => withTimeout(navigator.serviceWorker.ready);
  const current = async () => (await registration()).pushManager.getSubscription();
  const fail = (error: unknown) => {
    const refused = toDbError(error as never);
    if (refused.code === "LOGIN_AGAIN" || refused.code === "STAFF_INACTIVE") onLoginGone?.(refused.code);
    return refused;
  };
  const save = async (s: PushSubscription, language: string) => {
    const k = s.toJSON().keys ?? {};
    const args = { p_endpoint: s.endpoint, p_p256dh: k.p256dh, p_auth_secret: k.auth, p_language: language };
    const { error } = await withTimeout(Promise.resolve(app === "admin" ? client.rpc("admin_save_push_subscription", args)
      : client.rpc("save_push_subscription", { ...args, p_app: app })));
    if (!error) return;
    const refused = fail(error);
    // the cloud takes only a known push service's address (PUSH RULE point 9): the browser gives its own up too, so the
    // switch reads off beside the message. Why: the switch reads the browser alone. Example: a browser with another push
    // service showed "on" after the refusal, and its owner waited for "Your order is ready", which was never sent.
    if (refused.code === "PUSH_UNSUPPORTED") await s.unsubscribe().catch(() => false);
    throw refused;
  };
  const remove = async (endpoint: string) => {
    const { error } = await withTimeout(Promise.resolve(app === "admin" ? client.rpc("admin_remove_push_subscription", { p_endpoint: endpoint })
      : client.rpc("remove_push_subscription", { p_endpoint: endpoint, p_app: app })));
    if (error) throw fail(error);
  };
  const browserPushError = (e: unknown): DbError => {
    if (e instanceof DbError) return e;
    if (typeof DOMException !== "undefined" && e instanceof DOMException) {
      if (e.name === "NotAllowedError") return new DbError("PUSH_BLOCKED", e.message);
      if (e.name === "AbortError" && typeof navigator !== "undefined" && !navigator.onLine) return new DbError("OFFLINE", e.message);
      if (e.name === "NotSupportedError" || e.name === "InvalidStateError" || e.name === "AbortError") return new DbError("PUSH_UNSUPPORTED", e.message);
    }
    return toDbError(e as never);
  };

  return {
    async state(): Promise<PushState> {
      if (typeof window === "undefined") return "unsupported";
      if (isAppleMobile(navigator.userAgent, navigator.maxTouchPoints ?? 0) && !standalone()) return "needs_install";
      if (!supported()) return "unsupported";
      if (Notification.permission === "denied") return "blocked";
      if (Notification.permission !== "granted") return "off";
      return (await current()) ? "on" : "off";
    },
    async turnOn(language) {
      const s = await this.state();
      if (s === "unsupported") throw new DbError("PUSH_UNSUPPORTED");
      if (s === "needs_install") throw new DbError("NEEDS_INSTALL");
      // the browser's own question: asked only now, after the person tapped the switch
      if ((await Notification.requestPermission()) !== "granted") throw new DbError("PUSH_BLOCKED");
      const reg = await registration();
      let sub: PushSubscription;
      try {
        sub = (await reg.pushManager.getSubscription())
          ?? await withTimeout(reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: keyBytes(publicKey!) as BufferSource }));
      } catch (e) { throw browserPushError(e); }
      await save(sub, language);
    },
    async turnOff() {
      if (!supported()) return;
      const sub = await current();
      if (!sub) return;
      await remove(sub.endpoint);
      await sub.unsubscribe().catch((e) => { throw browserPushError(e); });
    },
    async refresh(language) {
      if (!supported() || Notification.permission !== "granted") return;
      const sub = await current();
      if (sub) await save(sub, language);
    },
    async forget() {
      if (!supported()) return;
      const sub = await current().catch(() => null);
      // signing out never fails because of this. A customer or an admin logging out with no internet: the device itself
      // gives up its notifications, so whoever holds it next never gets the last person's (a shared staff tablet keeps its
      // own). Why the admin too: an admin's alerts name every business's failures. Example: an admin signs out of a shared
      // laptop on a train; the cloud never heard, but the browser has no address left to send the next alert to. The cloud's
      // row is removed the next time the alert sender is told the address is gone (admin_alert_done).
      if (sub) await remove(sub.endpoint).catch(() => (app !== "staff" ? sub.unsubscribe().catch(() => false) : undefined));
    },
  };
}
