# Corrections service (`shared/services/corrections.ts`)

What it is for: the Corrections page (`CorrectionsDb`): `page` (the closed bills: list_closed_bills, 50 a page, sorted and
counted by the database, TABLE READ RULE), `refund`
(refund_bill), `returnItems` (return_items), `fixPayment` (correct_transaction: the right method and amount; paid short is
written off, paid above goes back by the right method). Each takes `tab`, whose debt the money comes off first and how much
(`TabPart`: a customer, and an amount or none for all they owe of what goes back), sent as p_debts; left out, everyone on
the bill's debt, the first put on it first (SEVERAL ON THE TAB RULE, 0253).

`supabase/corrections.ts`, tested on real rows in `supabase/corrections.int.test.ts`: on the development database Riva's
waiter sells two dishes on a takeaway paid by card, and the owner gives money back, takes a dish back and fixes the payment;
after each one the bill stays balanced (CLOSED BILL BALANCE RULE; NO DUMMY DATA RULE).
