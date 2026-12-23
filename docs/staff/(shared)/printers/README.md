# Printers (`apps/staff/app/(shared)/printers/`)

What it is for: the shop's printers by name, and which menu section's tickets (the kitchen, the bar) each one prints. Nobody
reads or types an address, and nothing is set on the router (sql/RULES.md: PRINTER RULE). Also which one prints the
bills and receipts (BILL PRINT RULE). Every business type uses it.

- Who sees it: every staff member reads it (list_printers); naming a printer, its sections and forgetting it need
  `manage_printers` (the database refuses others: NO_PERMISSION), and so does the bills printer. Print test needs it too; Look again needs only a staff member still active.
- Data: `shared/services/printers.ts` (`page`: list_printers, sorted, counted and paged by the database, TABLE READ RULE,
  with the sections no printer prints; `found` and `test`: the shop computer's own answers; `save`: set_printer; `forget`:
  remove_printer; `save` with `printsBills`: the bills printer; `addSection`: set_menu_printer; `removeSection`: remove_menu_printer) and `menu.sections` for the switches.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27; names, paper and Print test: 2026-12-03).
- **Printers:** the shared Table (Printer, Connected: Network or USB with the brand and model when the printer tells them,
  Prints: its sections, "Bills" for the bills printer, and "Not found" or "No name yet" at the end), sorted by Printer or by how many sections it prints, 50
  at a time. A printer the shop computer no longer finds is faded. One found for the first time is listed as "Printer 2", after
  the named ones. Why a number: every new printer looks the same until it prints.
- **Under it:** "2 of 2 printers · found by the shop computer", **Look again** (after a printer is plugged in; looking takes
  a few seconds and starts by itself when the page opens) and, in red, the sections no printer prints ("Desserts: no
  printer"). Why: a section added after the printers were set prints nowhere, and nothing else would say so.
- **The printer picked** (the detail column; the first until one is tapped): Network or USB printer, its model, its paper,
  found or not found now. One with no name yet shows the three steps (print a test, name it, choose its sections); a named one
  shows a switch per menu section, saved the moment it is turned (one at a time, so a double tap is one change). A section may
  print on two printers.
- **Bills and receipts** (a switch under the sections, a named printer only): this printer prints the bill when the waiter or
  the customer's app asks for it, and the receipt when the bill closes (the dishes, the total, the discount, the payments,
  change, debt with the customer's name, write-off, tips). One printer per business: turning it on here turns it off on the
  other one. Why one: the counter must know where the paper comes out.
- **Print cancelled dishes** (one switch in the row under the table, for every printer at once; on from the start): a dish cancelled
  after its ticket printed prints again on its section's printers, on a ticket of its own headed "Cancelled" (set_print_cancelled,
  CANCEL TICKET RULE). Why one switch: the owner wants it the same for the kitchen and the bar. Example: table 5's grill is cancelled
  a minute after it printed; the cook gets a "Cancelled" ticket and stops grilling it.
- **Print test** (only where the shop computer finds it): the printer prints its name in big letters. Why: it is the only way
  to see which of two identical printers is "Printer 2", and whether its paper's width is right.
- **Name it**, later **Name and paper**, in a window: the name (up to 60 letters, two printers never share one) and 80 or
  58 mm paper (80 unless chosen).
- **Forget it** (only for a printer the shop computer no longer finds), in its own window: its name goes and its sections stop
  printing on it, in one step; if it is found again it has no name.

## Each device
Large screen: the table beside the printer picked (340px column). Tablet: the printers as one list with its sort picker
beside it. Phone: the list and its legend, then the printer with Back, sliding in.

## Answers
INVALID_VALUE (no name), PRINTER_NAME_TAKEN, PRINTER_NOT_REACHED (off, no paper, gone), NOT_FOUND, NO_PERMISSION and the
shared ones; anything else UNKNOWN.

## Known limits
Only the shop computer can find and test printers: network printers on its own networks (port 9100) and USB printers on a
Linux or Windows PC (shop-pc/server/src/printing/printers.ts, usb-windows.ts; USB on macOS comes later). On Windows, a USB printer
that shows itself as a serial (COM) port, or only through its maker's own driver, is not found. On the cloud address the
page shows the printers already named, without Not found, Print test or Look again, and says to install Fasolya on a computer at the business and open it there (owner, 2026-12-07: a business with no shop
computer yet was told only "open it on the shop computer");
their names, paper and sections can still be changed there. A printer replaced, or moved from cable to Wi-Fi, has another
factory number and is set up again. The printers found with no name come after the table's pages (a shop has a few printers;
shortcut comment). Not yet tried on real printers.
