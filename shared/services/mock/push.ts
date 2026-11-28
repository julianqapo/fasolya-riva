// shared/services/mock/push.ts — pretend push on this device, for the unit tests (CLAUDE.md section 5): the same states
// and answers as the real one, without a browser or a cloud.
import { DbError } from "../errors.ts";
import type { PushService, PushState } from "../push.ts";

export function mockPush({ start = "off" as PushState, permission = "ask" as "ask" | "yes" | "no" } = {}): PushService & { saved: string[] } {
  let state: PushState = start;
  const saved: string[] = [];
  return {
    saved,
    state: async () => state,
    async turnOn(language) {
      if (state === "unsupported") throw new DbError("PUSH_UNSUPPORTED");
      if (state === "needs_install") throw new DbError("NEEDS_INSTALL");
      if (state === "blocked" || permission === "no") { state = "blocked"; throw new DbError("PUSH_BLOCKED"); }
      state = "on"; saved.push(language);
    },
    async turnOff() { if (state === "on") state = "off"; },
    async refresh(language) { if (state === "on") saved.push(language); },
    async forget() { /* the cloud forgets the device; the switch stays on for the next person */ },
  };
}
