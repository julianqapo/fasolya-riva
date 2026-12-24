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
- The admin app (`apps/admin/`) saves and removes its devices with `admin_save_push_subscription` and
  `admin_remove_push_subscription` instead (app `"admin"`). Why: an admin is no business's staff, and its devices live in
  `admin_push_subscription` (sql/RULES.md: ADMIN TABLE RULE).
- A browser whose push service the cloud does not know is refused with PUSH_UNSUPPORTED ("This browser cannot get notifications"), and a
  person keeps at most 10 devices, the oldest making room for a new one (PUSH RULE point 9, 0394). Why: the cloud sends to that
  address itself, so any address would let someone point it at another site. The browser then gives its own subscription up
  too, so the switch reads off beside the message (the same at `refresh`). Why: the switch reads the browser alone. Example:
  a browser with another push service showed "on" after the refusal, and its owner waited for "Your order is ready".
- `refresh(language)` — while push is on, each sign-in and each language change saves the device again for that person.
  Why: a shared tablet changes hands at the shift change; the notifications follow whoever is signed in.
- `forget()` — signing out makes the cloud forget this device (the browser keeps its permission). When the cloud
  cannot be reached, a customer's phone and an admin's device give up their notifications themselves (a shared staff tablet
  keeps its own; the admin since 2026-12-20, `supabase/push-forget.test.ts`). Why: a signed-out device must get nobody's
  notifications, and an admin's alerts name every business's failures. Example: an admin signs out of a shared laptop on a
  train; the alert sender finds no device there, and removes the cloud's row when the push service says it is gone. A login the database refused signs out without it (the database would refuse
  the removal too); the device then gets nothing either, because its next saved person is the next one to sign in.
- Implementation: `supabase/push.ts` (the browser and the cloud). Tested on real rows in `supabase/push.int.test.ts`, on
  the development copy of the cloud database (NO DUMMY DATA RULE): the owner and a customer save their devices, an app
  order and the kitchen's "ready" queue their notifications, and the push sender's own steps (`push_batch`, the words of
  `message.ts`, `push_done`, `push_later`) find each device in its language, once; a device the push service calls gone is forgotten,
  and one it is busy for is sent again alone, never the device that already has it (0402). New notifications are taken
  before the ones waiting for another try (0403, `sql_test/attack/36_push_outbox.sql` N32). A device that gives no answer
  gets it once more only, and that one takes the first one's place on the screen (the same `tag`, shown by both apps'
  `public/sw.js`; 0404, `cloud/functions/push-sender/message.test.ts`). Why: it may have it already; Sara's phone rang for
  one order again and again.
  Why: a notification is a change in the database, so the database can be asked; only the phone's push service is a
  stand-in (made-up device addresses, nothing sent). The browser's own question and subscription are tried on a real
  device; the two plain helpers are in `push.test.ts`.
- **Inside Fasolya's Android app** (`shared/services/android-push.ts`; owner, 2026-12-22): the same interface over the app's own connection to the
  shop PC (docs/staff-android/README.md, Alerts), picked in `apps/staff/services.container.ts` when the page finds `window.fasolyaApp`. It gives the
  app this device's staff login while it is on. Its own error: PUSH_STAFF_LOGIN (an email login cannot be given to it), and NO_PERMISSION when app orders
  are not this person's to answer. `openSettings()` is there only here: it opens the device's own notification settings, to undo a "no".
  Tested in `android-push.test.ts`.
- Used by `apps/staff/app/staff-push.ts` (the switch's hook) and `session.tsx` (sign-out). The switch itself is
  `shared/ui/components/PushSwitch.tsx`, in the user card's window (AppShell `notifications`).
