# Printers service (`shared/services/printers.ts`)

What it is for: the Printers page (`PrintersDb`, sql/RULES.md: PRINTER RULE): `page` (the Printers table: list_printers, 50 a
page, sorted and counted by the database, TABLE READ RULE, with the sections no printer prints), `found` (the printers the shop
computer finds: factory number, network or USB, brand and model; null where no shop computer is reached), `test` (that printer
prints its name in big letters), `save` (set_printer: its name and paper, and with `printsBills` whether it prints bills and
receipts, one per business, BILL PRINT RULE; left out, it stays as it is), `setPrintCancelled` (set_print_cancelled: the
business's one "Print cancelled dishes" switch, CANCEL TICKET RULE; `page` gives it as `printCancelled`), `forget` (remove_printer), `addSection`
(set_menu_printer), `removeSection` (remove_menu_printer), `problems` ("Printer problem": list_print_problems, the bills with a
line not printed a minute after it was sent, or whose bill or receipt still waits for the bills printer: `what`). `supabase/printers.ts` (`found` and `test` ask the shop PC itself,
/printers/v1/found and /printers/v1/test, when the app runs on its address, with the login this device holds: a staff login
or an owner's email login. Why both: an owner signed in with their email on the PC of a cloud business was signed out by opening Printers). Tested on real rows in
`supabase/printers.int.test.ts` on the development database (NO DUMMY DATA RULE); no pretend version.
