# Insights service (`shared/services/insights.ts`)

What the Insights page asks of the database (0355, ADVANCED REPORTS RULE). Reads only.

| Method | Database | Answer |
|---|---|---|
| `baseCurrency()` | `currency` (its read policy) | the base currency's code, every money value is in it |
| `forecast(q)` | insight_forecast (counted by fn_stock_forecast, 0401) | 50 stock products with left, next 7 / 30 days, what to buy, how long it lasts, what will expire; the coming occasions; how many forecasts are good, rough or none |
| `suppliers(filter, q)` | insight_suppliers | 50 bought products with the last price paid, the cheapest supplier in use, the saving, the biggest price rise, every supplier's latest price |
| `shoppingList(days)` | insight_shopping_list (the same count, fn_stock_forecast) | what to buy for 7 or 30 days, grouped by each product's cheapest supplier, each group's total and the whole order's |
| `waste(from, q)` | insight_waste | 50 products with what was damaged and expired since `from`, and its cost |
| `profit(from, q)` | insight_profit | 50 products with what was sold since `from`, sales, cost, profit and margin |
| `busyHours(from)` | insight_busy_hours | bills and sales by weekday and hour, and how many of each weekday the period held |

`q` is the sort, its direction, the language names are sorted in, and the offset (TABLE READ RULE). Errors: NO_PERMISSION
(not the owner, no advanced_reports), INVALID_VALUE.

- Supabase version: `shared/services/supabase/insights.ts`; the shop PC answers the same paths, so it is also the
  LocalServerAdapter's.
- Tested on real rows: `shared/services/supabase/insights.int.test.ts` (skipped without the development database); the
  database's own tests are `sql_test/65_insights.sql` and `sql_test/attack/109_insights.sql`.
