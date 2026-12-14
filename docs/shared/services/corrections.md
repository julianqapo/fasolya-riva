# Corrections service (`shared/services/corrections.ts`)

What it is for: the Corrections page (`CorrectionsDb`): `page` (the closed bills: list_closed_bills, 50 a page, sorted and
counted by the database, TABLE READ RULE), `refund`
(refund_bill), `returnItems` (return_items), `fixPayment` (correct_transaction: the right method and amount; paid short is
written off, paid above goes back by the right method). Each takes `tab`, whose debt the money comes off first and how much
(`TabPart`: a customer, and an amount or none for all they owe of what goes back), sent as p_debts; left out, everyone on
the bill's debt, the first put on it first (SEVERAL ON THE TAB RULE, 0253).
`latePayments` (list_late_online_payments: online payments that reached no bill, newest first; a debt's names its customer, `idDebtCustomer` and `debtCustomerName`, 0321) and `giveBack`
(give_back_online_payment: given back in cash from the drawer, or through the provider's own app; once per payment) are the
page's "Paid online, not on a bill" (ONLINE PAYMENT GATEWAY RULE point 10, 0303).

`supabase/corrections.ts`, tested on real rows in `supabase/corrections.int.test.ts`: on the development database Riva's
waiter sells two dishes on a takeaway paid by card, and the owner gives money back, takes a dish back and fixes the payment;
after each one the bill stays balanced (CLOSED BILL BALANCE RULE; NO DUMMY DATA RULE). Ali, a new hire the owner lets only
take orders, is refused each one (NO_PERMISSION). Why Ali and not the waiter: Riva's test waiter holds corrections since 0262,
so the refusals tried with the waiter failed and proved nothing. The online payments in
`supabase/late-payments.int.test.ts`, on the development copy of the cloud: Sara pays twice with FastPay while the cashier closes
table 5 with cash; the waiter sees both, gives 1,000 back in cash (the drawer goes down once, a retry changes nothing, another
tap is refused) and 500 through FastPay's app (the drawer unchanged); Adam sees none.
