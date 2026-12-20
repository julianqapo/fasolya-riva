# Alerts (`apps/admin/app/alerts/`)

**For:** what the alert job found (a critical error, a silent shop PC, a stuck sync, a night job missed, a push not sent, a
missing backup), newest first, with whether its email and notification went out.

- **All / Not seen** (`alert-show`), with the count not seen.
- The alerts shown are marked seen (`admin_mark_alerts_seen`) and the menu's count is read again; a failed mark is tried
  again the next time. Why: opening the page is reading them; a separate "mark read" button would be one more tap per alert.
- `admin_list_alerts` takes no sort, so the table has one fixed order (newest first), shown by its arrow. Gap against
  STRICT SCREEN RULES 18, told to the owner: a sort per heading needs the function to take one.
