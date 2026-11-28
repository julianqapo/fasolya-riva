# Customer app (`apps/customer/`, go.fasolya.com)

The customer app, built exactly as designed in `parked/apple-design/customer.html`, layout **Fresh** (owner, 2026-11-27).
It runs as a Next.js server on the cloud only (CLAUDE.md section 2, How each app is served) and talks only to the
cloud: reads straight from Supabase, every write through the customer cloud API (`cloud/functions/customer-api`,
WHO LOGS A FAILED ACTION). Why: a failed write must be logged for the developer, and the phone may not write that log.

**The frame** (`app/customer-shell.tsx`): a white page, never the staff side menu. Why: a customer must never feel they
opened a tool for staff.
- Phone: Back and the page's buttons (the `?` last), the large title, the page's tools, the page scrolling inside
  itself, its floating bar, and a floating tab bar with Places, Orders, History, Account.
- Tablet and desktop: a top bar (Fasolya, the four tabs in a pill, the page's tools, the customer's picture, the `?`
  last), the page centred (at most 1240px), the detail as a floating card beside it.
- Colours: the studio's names map onto the theme tokens (`--label` → `--text-primary`, `--fill` → `--bg-canvas`, the
  page → `--bg-surface`); the studio's hairline rings are real `1px` borders (DEPTH AND SHADOWS: only the four soft
  shadows). The `?` stays the last thing in the top bar (HELP AT THE END OF THE TOP BAR), so the picture sits before it.
- A place's logo colour is one of four theme tones picked by its id (no colour is saved per place).

**Pages:** [Login](login/README.md) · [Places](places/README.md)

**Words:** each page's own `i18n/`, plus the frame's words (`app/frame-i18n/`, added by `withFrame`).
