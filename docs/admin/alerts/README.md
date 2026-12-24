# Alerts (`apps/admin/app/alerts/`)

**For:** what the alert job found (a critical error, a silent shop PC, a stuck sync, a night job missed, a push not sent, a
missing backup), newest first, with whether its email and notification went out.

- **Push not sent** means a notification no device has after 15 minutes (the sender is down, or every push service
  refuses). One some devices already have, waiting only for a busy device, is no alert (0403). Why: the sender then
  works. Example: Sara's tablet has "Your order is ready" and her old phone is busy for 20 minutes.
  One whose devices gave no answer twice is given up (0404), so it is no alert either: Errors shows it as PUSH_NO_ANSWER.

- **All / Not seen** (`alert-show`), with the count not seen.
- A critical error's **Last** is when it reached the cloud, not when it happened (ADMIN ALERT RULE point 6); the Errors page
  shows when it happened. Why: a shop PC offline for a day sends its errors when its internet is back, and they must still
  be alerted. Example: Riva's PC fails on Friday at 21:00 and is offline until Sunday at 10:00; the alert says Sunday 10:00,
  Errors says Friday 21:00.
- The alerts shown are marked seen (`admin_mark_alerts_seen`) and the menu's count is read again; a failed mark is tried
  again the next time. Why: opening the page is reading them; a separate "mark read" button would be one more tap per alert.
- `admin_list_alerts` takes no sort, so the table has one fixed order (newest first), shown by its arrow. Gap against
  STRICT SCREEN RULES 18, told to the owner: a sort per heading needs the function to take one.
