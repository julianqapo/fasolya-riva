# Settings (`apps/admin/app/settings/`)

**For:** who may open the admin app, where alert emails go, this device's notifications, and what every admin did.

- **Admins**: each admin, when added, whether they ever logged in; "You" on oneself. **+ Admin** (`add-admin`): the email
  and the reason → `admin_add_admin`. **Switch off** (`disable-admin`, never on oneself: ADMIN_SELF): a red window, the
  reason → `admin_disable_admin`; their devices stop getting notifications.
- **Delete** (`delete-admin`, owner 2026-12-20): a red window, the reason → `admin_delete_admin`. The admin is gone from the
  list and refused from their next call; their open app shows the login at its next read, or within a minute
  (`session.tsx` asks again every minute). What they did stays on the record. Added again with **+ Admin**, they come back.
- **Main admin**: support@fasolya.com has no Switch off and no Delete (ADMIN_KEPT; the table refuses it too). Why: it is
  Fasolya's own mailbox, the one admin that can always get in. Example: a new admin deletes it by mistake, then leaves;
  nobody could open the app any more.
- **Alert emails**: each address and who added it. **+ Email** (`add-email`) → `admin_add_alert_email`; **Remove**
  (`remove-email`, red) → `admin_remove_alert_email`.
- **This device**: the shared notifications switch (`admin_save_push_subscription`, `admin_remove_push_subscription`).
- **What admins did**: `admin_list_actions`, newest first, 20 at a time, who, when, on which business and the reason.

Every change takes a reason of 3 to 500 characters (kept on `admin_action`), may first open "Confirm it's you", and is safe
to send twice: the database answers "already" and saves nothing, and the toast says so. Desktop and a wide tablet: the
three lists in one column, the log beside it, each scrolling inside itself; narrow: one under the other; phone: one column.
