// shared/services/android-push.ts — "Notifications on this device" inside Fasolya's own Android app (apps/staff-android; owner, 2026-12-22). Its page has no
// Web Push, so the app itself stays connected to the shop PC and rings (AlertService.java); this tells it when and for whom. The same
// interface as in a browser (supabase/push.ts), so no page knows the difference; services.container.ts picks it.
//   - The app gets this device's staff login, only from the shop PC's own page, and only while it is on: it asks the shop PC as that person,
//     so it hears what they may see and stops when the login does (STAFF TOKEN RULE).
//   - Asked with {do: "alerts", id, want, token, language}, it answers {alerts: "on" | "off" | "blocked", id} (MainActivity.java: alerts).
//   - An owner signed in with their email (a business on the cloud) has no such login: PUSH_STAFF_LOGIN says what to do.
import { DbError } from "./errors.ts";
import type { PushLanguage, PushService, PushState } from "./push.ts";

/** window.fasolyaApp: Android puts it into the shop PC's own page only. */
export type AndroidBridge = { postMessage(message: string): void;
  addEventListener(type: "message", heard: (e: { data: unknown }) => void): void };

/** The app's answers come at once; turning it on waits for a person to answer Android's own question. */
const ANSWER_MS = 5_000, PERSON_MS = 120_000;

/** login: the staff login this device holds, or null. mayHear: throws NO_PERMISSION when app orders are not this person's to answer. */
export function androidPush(app: AndroidBridge, login: () => string | null, mayHear: () => Promise<void>, answerMs = ANSWER_MS): PushService {
  let last = 0;
  const waiting = new Map<number, (s: PushState) => void>();
  app.addEventListener("message", (e) => {
    try {
      const m = JSON.parse(String(e.data)) as { id?: unknown; alerts?: unknown };
      if (m.alerts === "on" || m.alerts === "off" || m.alerts === "blocked") waiting.get(Number(m.id))?.(m.alerts);
    } catch { /* not an answer to this */ }
  });
  const ask = (want: string, more: object = {}, ms = answerMs) => new Promise<PushState>((done, no) => {
    const id = ++last;
    const late = setTimeout(() => { waiting.delete(id); no(new DbError("TIMEOUT")); }, ms);
    waiting.set(id, (s) => { clearTimeout(late); waiting.delete(id); done(s); });
    app.postMessage(JSON.stringify({ do: "alerts", id, want, ...more }));
  });
  const me = (language: PushLanguage) => { const token = login(); if (!token) throw new DbError("PUSH_STAFF_LOGIN"); return { token, language }; };

  return {
    state: () => ask("state"),
    async turnOn(language) {
      const who = me(language);
      await mayHear();
      if ((await ask("on", who, PERSON_MS)) !== "on") throw new DbError("PUSH_BLOCKED");
    },
    async turnOff() { await ask("off"); },
    // someone else signed in: it rings for them, or not at all when app orders are not theirs. No answer from the shop PC is no reason to stop:
    // the app asks as this person every time anyway
    async refresh(language) {
      const who = me(language);
      try { await mayHear(); } catch (e) { if (e instanceof DbError && e.code === "NO_PERMISSION") { await ask("pause"); return; } }
      await ask("follow", who);
    },
    // signing out never waits for it, and never fails because of it
    async forget() { await ask("pause").catch(() => undefined); },
    async openSettings(language) { const token = login(); await ask("settings", token ? { token, language } : {}); },
  };
}
