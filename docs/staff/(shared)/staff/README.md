# Staff (`apps/staff/app/(shared)/staff/`)

What it is for: who works here, their POS logins, and what each person may do. Every business type uses it.

- Who sees it: adding and changing logins is the owner's (add_staff, update_staff refuse others); permissions need
  `grant_permissions`, and only permissions the caller holds (GRANT LIMIT RULE).
- Data: `shared/services/staff.ts` (`load`, `add`, `update`, `setPermission`): reads `staff`, `access_list`,
  `access_permission`; writes only through add_staff, update_staff, set_staff_permission. A password typed in the window
  goes to the database function once (stored only as a hash there) and is kept nowhere in the app.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** **+ Person** at its end (the phone: in the action bar at the bottom, owner, 2026-12-06). Why the action bar: the page's main action sits under the thumb on every phone page, as on the Bill; in the band it sat at the top, out of reach, and pushed the list down.
- **Team:** one list edge to edge in the part's own colour, rows split by hairlines (owner, 2026-12-20: a rounded card on grey left an empty grey frame), the owner first, each with a badge of the username's first two letters and how many
  permissions they hold ("Owner · can do everything"); a login switched off is faded with "Off". Under it: "5 people · 4
  can log in". Few people work in one business, so the team is a list, not a 50-at-a-time table.
- **The chosen person** (the detail column; the first until one is tapped): "Signs in with riva · sara", the business's link
  name and their username, what they type at sign-in (owner, 2026-12-06; not for an owner without a username); the add and
  edit windows say the same under the password. Why: the owner could not tell a new waiter the link name. Then "Can log in" and every permission as a switch, in short
  titled groups (Orders, Money at the table, Stock and suppliers, Cash and expenses, Running the business; owner, 2026-12-07:
  22 switches in one list had to be read top to bottom to find one). "Write off a bill" and "Give discounts" are no longer listed: one switch,
  "Discounts, write-offs, corrections and refunds", covers every write-off and a bill's discount (owner, 2026-12-09, 0261,
  0262; why: with separate ones, a login refused a bill's write-off closed it as a debt and wrote the debt off, or set 100% off). "Manage tables and rooms" reads "Manage tables" in a
  restaurant (a type key, perm.manage_places.named.restaurant), since a restaurant has no rooms. Each
  is saved the moment it is turned (update_staff, set_staff_permission), one at a time so a double tap is one change; a
  refusal shows its reason and the switch stays as the database has it. Why: the design says "it works at once"; a
  permissions window with Save hid what a person may do behind a second tap. The owner may do everything, and their
  switch cannot be turned (ADMIN_LOCKED). **Remove** and **Edit** at the foot.
- **Windows** (ADD AND CHANGE IN A WINDOW): a new person (username, password with the STAFF PASSWORD RULE as a checklist that
  ticks each part as it is typed, the shared `PasswordRules`, and checked first); edit (username, a new password or empty to keep it; a new password or a switch-off logs them out everywhere:
  STAFF TOKEN RULE); remove (a warning: they can no longer log in, what they did stays in the history).

## Each device
Large screen: the team beside the person (340px column). Tablet: the same, the person's column wider. Phone: the team,
then the person with Back, each level sliding in. Measured with no page scroll at 390×844, 820×1180 and 1180×820.

## Answers
INVALID_VALUE, WEAK_PASSWORD, USERNAME_TAKEN, ADMIN_LOCKED, PERMISSION_NOT_HELD, NOT_FOUND, and the page's own
NAME_REQUIRED, PASSWORD_REQUIRED, plus the shared ones; anything else UNKNOWN.
