# Corrections service (`shared/services/corrections.ts`)

What it is for: the Corrections page (`CorrectionsDb`): `page` (the closed bills: list_closed_bills, 50 a page, sorted and
counted by the database, TABLE READ RULE; `closedPage` gives the same pages for the pretend service), `refund`
(refund_bill), `returnItems` (return_items), `fixPayment` (correct_transaction: the right method and amount; paid short is
written off, paid above goes back by the right method). `supabase/corrections.ts` and `mock/corrections.ts` (tested).
