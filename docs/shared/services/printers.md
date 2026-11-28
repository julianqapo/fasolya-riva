# Printers service (`shared/services/printers.ts`)

What it is for: the Printers page (`PrintersDb`): `page` (the Printers table: list_printers, 50 a page, sorted and counted
by the database, TABLE READ RULE, with the sections no printer prints; `printerPage` gives the same pages for the pretend
service), `found` (the printers the shop computer finds, with network or USB; null where no shop computer is reached),
`addSection` (set_menu_printer), `removeSection` (remove_menu_printer). `supabase/printers.ts` (found is always null on
the cloud) and `mock/printers.ts` (tested).
