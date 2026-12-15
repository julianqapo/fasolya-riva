# Reports service (`shared/services/reports.ts`)

What it is for: the Reports page's figures (`ReportsDb.load(from)`): sales of the bills closed since `from`, counted by
report_period_sales (how many, the total, the discounts; the bills stay in the database; never profit: COST READ RULE),
business_summary per currency, and how many suppliers and customers are owed; `months` (the month-end table:
list_month_ends, 50 a page, sorted and counted by the database, TABLE READ RULE); `owed` (read_owed, 0354: the Dashboard's two cards, what is owed to suppliers with what is late, and by
customers with how many unpaid bills, each null when the login may not see it).

`supabase/reports.ts`, tested on real rows in `supabase/reports.int.test.ts`: on the development database Riva's waiter sells
a dish with a discount for cash and closes a bill opened by mistake, and the owner puts a dish on a customer's tab; the
report counts exactly one sale (never the empty bill), its discount, the cash and the customer's debt (NO DUMMY DATA
RULE). A bill counts in the period it was paid (`discharged_at`), never the one it was opened in. Why: table 4 sits down at
23:40 and pays 60,000 IQD at 00:20; counted by its opening, "Today" leaves it out while the drawer holds it. Month-end rows come only from the nightly job at a month's end, so their paging with rows is tested in
`sql_test/60_nightly_jobs.sql`.
