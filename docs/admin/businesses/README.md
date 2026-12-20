# Businesses (`apps/admin/app/businesses/`)

**For:** finding any business, its status and months, and adding a month paid by hand until the payment gateway exists.

- **Type ▾** (`biz-type`), **Status ▾** (`biz-status`: all, paid, free month, unpaid, closed, working this week, quiet
  this week), **Search** (name or link name). The table is `admin_list_businesses`, sorted by any heading with its arrow
  (newest first at the start), 20 at a time, "20 of 312" (STRICT SCREEN RULES 18).
- A row (`biz-row`) opens the business's window (`admin_business_detail`, read with `useRecord`, so a late answer never
  shows under another business): its status, link, owner's email, type and mode, dates; its months newest first with
  where each came from (free, online, admin) and when one was taken back; the last 50 admin actions on it.
- **Add a month** (`add-month`, off for a closed business): the plan (its price comes from the plan, never typed) and the
  reason (how it was paid), then **Add the month** (`save-month`) → `admin_add_month` with a request key: a "Try again"
  after a lost answer adds it once; a save with no answer freezes the window (FREEZE RULE).
- **Take back** (`reverse-month`, only where `can_reverse`: the newest month an admin added, not taken back): a red window
  that says it cannot be undone, the reason, then **Take back** (`reverse-save`) → `admin_reverse_month`. MONTH_PAID_ONLINE
  and ADMIN_NOT_LATEST_MONTH have their own words.
- Every change may first open "Confirm it's you" (ADMIN_CODE_NEEDED).

Prices are kept in cents of their currency (`subscription_plan.fee`), shown divided by 100. Desktop: the shared Table;
tablet and phone: one list with its sort and count; the windows are sheets on the phone.
