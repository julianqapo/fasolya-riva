# Staff app: the error pages (`apps/staff/app/error.tsx`, `global-error.tsx`)

Added 2026-12-02 (CLAUDE.md section 9: every page has an error boundary; if one page crashes, it shows "Something went
wrong" with Try again, and the rest of the app keeps working).

- **A page that crashes** (`error.tsx`) is replaced by "Something went wrong" in the staff shell: the side menu, the user
  card and the `?` stay, so the waiter can open another page. The page shows "Try again, or open another page." and Try
  again, which draws the page again. The crash is logged in the console for the developer. Its help: `crashedHelp`
  (`error-help.ts`), with the shell's own buttons. Why: one broken page showed Next.js's own bare error page, in English,
  and the side menu was gone, so a waiter in the middle of service could not reach the Floor or the Bill.
- **When what every page sits in crashes** (the providers, or the shell while `error.tsx` draws it), `global-error.tsx`
  shows the same message on its own page, in the device's remembered language and its address's theme (the same CSS and
  boot script as `layout.tsx`, `boot.ts`), and Try again reloads the app.
- **Words:** `crashed.*`, `help.crashed.*` and `help.crashed_retry.*` in `shared/ui/i18n/`, shared with the customer app's
  error pages (docs/customer/README.md), so both apps say it the same way.
- **A sign-in that could not be checked** (`not-checked.tsx`) uses the same box and help file: docs/staff/login/README.md.
- **Guard:** `apps/staff/app/error-pages.test.ts`.
