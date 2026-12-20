# Overview (`apps/admin/app/overview/`)

**For:** seeing at a glance whether every business and backup is fine. Reads only.

- **Type strip** (`overview-type`): All, or one business type; only the Businesses card follows it.
- **Businesses** card: all, paid, free month, unpaid (red when any), closed, working this week (a Log row in the last 7
  days and not closed), joined in 7 and 30 days (`admin_business_counts`). **Open** (`open-businesses`).
- **Backups** card: green with the last copy's time, red "No copy in the last 26 hours" (`admin_list_backups.missing`),
  and the last five copies with their size.
- **Alerts** card: how many no admin opened, the newest five (`admin_list_alerts`). **Open** (`open-alerts`).
- **Shop PCs** card: how many have a problem, how many wait for approval (`admin_list_shop_pcs`). **Open** (`open-pcs`).

Each card loads, fails and retries on its own, and all four are read again every minute, keeping what is on screen.
Why: one slow function must not hide the others. Desktop: the counts across the top, the three cards side by side;
tablet: two by two; phone: one column that scrolls inside the page.
