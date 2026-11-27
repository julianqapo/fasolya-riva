# Staff (`apps/staff/app/(shared)/staff/`)

What it is for: who works here, their POS logins, and what each person may do. Every business type uses it.

- Who sees it: adding and changing logins is the owner's (add_staff, update_staff refuse others); permissions need
  `grant_permissions`, and only permissions the caller holds (GRANT LIMIT RULE).
- Data: `shared/services/staff.ts` (`load`, `add`, `update`, `setPermission`): reads `staff`, `access_list`,
  `access_permission`; writes only through add_staff, update_staff, set_staff_permission. A password typed in the window
  goes to the database function once (stored only as a hash there) and is kept nowhere in the app.

## What staff see and do
- **Header band:** All, Active and Suspended as tiles with their counts.
- **Team:** the owner first (a crown; "No POS login yet" until the owner sets a POS username), then each person with how many things they may do, or Suspended.
- **Person:** username, state, **Edit**; what they may do in four groups (bills, stock and suppliers, money, setup) as
  chips; **Permissions**. The owner may do everything; nobody can change that (ADMIN_LOCKED).
- **Windows** (ADD AND CHANGE IN A WINDOW): add staff (username, password with the STAFF PASSWORD RULE shown and checked
  first), edit (username, a new password or empty to keep it, Active, Remove; a new password or a suspension logs them out
  everywhere: STAFF TOKEN RULE), permissions (a switch each, by group, saved together; each one refused says why).

## Each device
Large screen and tablet: the team beside the person (2 : 3), each scrolling inside itself and folding to a strip. Phone:
the team, then the person with Back, each level sliding in; Add staff or Permissions in the bar under the thumb. The
permissions window holds 23 switches: on a phone its list scrolls inside the sheet.

## Answers
INVALID_VALUE, WEAK_PASSWORD, USERNAME_TAKEN, ADMIN_LOCKED, PERMISSION_NOT_HELD, NOT_FOUND, and the page's own
NAME_REQUIRED, PASSWORD_REQUIRED, plus the shared ones; anything else UNKNOWN.
