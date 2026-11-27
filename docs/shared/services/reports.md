# Reports service (`shared/services/reports.ts`)

What it is for: the Reports page's figures (`ReportsDb.load(from)`): sales of the bills closed since `from` (totals only,
never profit: COST READ RULE), business_summary per currency, and the latest month-end snapshots. `supabase/reports.ts`
and `mock/reports.ts`.
