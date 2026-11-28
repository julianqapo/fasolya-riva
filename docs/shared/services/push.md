# Push service (`shared/services/push.ts`)

What it is for: "Notifications on this device" (CLAUDE.md section 8). The cloud sends (PUSH RULE); this service only
says whether this device gets them and turns them on or off.

- `state()` — `unsupported` (no Web Push in this browser, or no push key set in the app's environment), `needs_install`
  (an iPhone or iPad in the browser: push works only in the app opened from the home screen), `blocked` (the person said
  no in the browser's own question), `off`, `on`.
- `turnOn(language)` — asks the browser's permission only now (after the tap), subscribes through the app's service
  worker with the push key (`NEXT_PUBLIC_VAPID_PUBLIC_KEY`), and saves it with `save_push_subscription` (the person from
  the login, never sent). Errors: PUSH_BLOCKED, PUSH_UNSUPPORTED, NEEDS_INSTALL, and the login's own.
- `turnOff()` — `remove_push_subscription`, then the browser's subscription goes.
- `refresh(language)` — while push is on, each sign-in and each language change saves the device again for that person.
  Why: a shared tablet changes hands at the shift change; the notifications follow whoever is signed in.
- `forget()` — signing out makes the cloud forget this device (the browser keeps its permission). Why: a signed-out
  tablet must get nobody's notifications. A login the database refused signs out without it (the database would refuse
  the removal too); the device then gets nothing either, because its next saved person is the next one to sign in.
- Implementations: `supabase/push.ts` (the browser and the cloud), `mock/push.ts` (tests, `mock/push.test.ts`).
- Used by `apps/staff/app/staff-push.ts` (the switch's hook) and `session.tsx` (sign-out). The switch itself is
  `shared/ui/components/PushSwitch.tsx`, in the user card's window (AppShell `notifications`).
