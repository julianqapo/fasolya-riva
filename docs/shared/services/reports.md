# Reports service (`shared/services/reports.ts`)

What it is for: the Reports page's figures (`ReportsDb.load(from)`): sales of the bills closed since `from` (totals only,
never profit: COST READ RULE), business_summary per currency, and how many suppliers and customers are owed; `months` (the month-end table:
list_month_ends, 50 a page, sorted and counted by the database, TABLE READ RULE; `monthPage` gives the same pages for the
pretend service). `supabase/reports.ts` and `mock/reports.ts` (tested).
