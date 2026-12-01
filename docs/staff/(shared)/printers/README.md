# Printers (`apps/staff/app/(shared)/printers/`)

What it is for: which printer prints which menu section's tickets (the kitchen, the bar), and the printers the shop
computer finds. Every business type uses it.

- Who sees it: every staff member reads it (menu_printer's read policy); switching a section on or off needs
  `manage_printers` (the database refuses others: NO_PERMISSION, shown as a toast).
- Data: `shared/services/printers.ts` (`page`: list_printers, sorted, counted and paged by the database, TABLE READ RULE,
  with the sections no printer prints; `found`: the printers the shop computer finds; `addSection`: set_menu_printer;
  `removeSection`: remove_menu_printer) and `menu.sections` for the switches.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Printers:** the shared Table (Printer, Connected: Network or USB, Prints: its sections, and "Not found" at the end),
  sorted by Printer or by how many sections it prints, 50 at a time. A printer the shop computer no longer finds is faded.
  Under it: "2 of 2 printers · found by the shop computer" and, in red, the sections no printer prints ("Desserts: no
  printer"). Why: a section added after the printers were set prints nowhere, and nothing else would say so.
- **The printer picked** (the detail column; the first until one is tapped): Network or USB printer, found or not found
  now; a switch per menu section, saved the moment it is turned (one at a time, so a double tap is one change). A printer
  with no section left leaves the list, unless the shop computer still finds it. A section may print on two printers.
- **Forget it** (only for a printer the shop computer no longer finds), in its own window: its sections stop printing
  on it; if it is found again it comes back with no sections.

## Each device
Large screen: the table beside the printer picked (340px column). Tablet: the printers as one list with its sort picker
beside it. Phone: the list and its legend, then the printer with Back, sliding in.

## Answers
INVALID_VALUE, NOT_FOUND, NO_PERMISSION and the shared ones; anything else UNKNOWN.

## Known limits
Only the shop computer can find printers: network printers on its own networks (port 9100), the ones named in its
FASOLYA_PRINTERS setting, and USB printers on a Linux PC (shop-pc/server/src/printers.ts); a printer's name is its address
("192.168.1.50"), so give each one a fixed address on the router. USB on Windows and macOS comes later (owner,
2026-12-01). On the cloud address the page shows
the printers already set, without Connected or Not found, and says to open it on the shop computer; a new printer can be
set only there (`found` answers null on the cloud: shortcut comment in `shared/services/supabase/printers.ts`). The
printers it finds that print nothing yet come after the table's pages (a shop has a few printers; shortcut comment).
