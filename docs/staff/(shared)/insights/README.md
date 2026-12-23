# Insights (`apps/staff/app/(shared)/insights/`)

What it is for: helping the owner run the business ahead of time: what to buy before it runs out, who sells each product
cheapest and who raised a price, what is thrown away, which items earn the money, and when the business is busy. Every
business type uses it. Reads only: nothing here changes data, so it has no windows.

- Who sees it: the owner and staff with `advanced_reports` (ADVANCED REPORTS RULE, sql/RULES.md; owner, 2026-12-15).
  `view_reports` alone does not open it. Why: it puts each item's profit and each supplier's price on one screen.
- Data: `shared/services/insights.ts` (`forecast`, `suppliers`, `waste`, `profit`, `busyHours`, `baseCurrency`), each tab one
  database function that counts, sorts and pages (TABLE READ RULE): insight_forecast, insight_suppliers, insight_waste,
  insight_profit, insight_busy_hours (0355). The base currency's code from `currency`. The forecast and the shopping list
  read one count, fn_stock_forecast (0401), whose work grows in step with the products. Why: a staff read holds the
  business lock, so a slow page stops every tablet. Example: with 300 products it once passed the shop PC's 10 seconds, and
  no order was sent meanwhile.

## What staff see
- **Top bar:** the six tabs (Forecast, Shopping list, Suppliers, Waste, Profit, Busy hours, the one chosen remembered on the device);
  for Waste, Profit and Busy hours the period (Today, 7 days, This month, This year: `shared/services/period.ts`, shared with
  Reports); for Suppliers the filter (All, Cheaper elsewhere, Price raised); for Shopping list 7 or 30 days.
- **Forecast** (INSIGHT FORECAST RULE, INSIGHT OCCASION RULE): cards for the occasions of the next 30 days and how many
  products have a forecast (from last year, rough, too new); the table: Product, Left, Next 7 days, Next 30 days, Buy for
  7 days, Buy for 30 days, Lasts, Will expire. It opens sorted by Buy for 7 days, largest first. A rough or missing forecast
  says so under the product. Example: a café that sold 70 colas a day last Christmas week, and 40 in November, sees about
  70 a day for this Christmas week, not 40.
- **Shopping list** (insight_shopping_list, 0356): the forecast's "buy for 7 (or 30) days" at each product's cheapest
  supplier still in use, one group per supplier with its lines (product, how many at what price, the line's total) and the
  order's total; products never bought from a supplier last, under "No supplier price yet". Pieces, portions and trays are
  whole numbers. Cards: the order's total and how many suppliers; how many products, and how many have no supplier price.
- **Suppliers:** a card with what the last 30 days' purchases would have cost less at the cheapest prices, and how many
  products are cheaper elsewhere or had a rise; the table: Product (per unit), Paid last (price and supplier), Cheapest
  (price and supplier, only suppliers still in use), Saving each, Saving 30 days, Price rise (+11%, Al-Noor: 450 → 500).
  Every price is for one unit in the base currency, so a crate of 24 and a box of 12, or dinars and dollars, compare
  fairly. Only purchases of the last 365 days count.
- **Waste:** cards for the whole waste cost, damaged and expired; the table: Product, Damaged, Expired, Units, Cost (each
  unit at its own batch's cost). A mistake undone counts on the day it was undone; returns to a supplier are not waste.
- **Profit:** cards for the profit (and margin) and the sales (and cost); the table: Product, Sold, Sales, Profit, Margin.
  Before bill discounts (Reports shows discounts); a cancelled line is not a sale.
- **Busy hours:** the busiest hour of an average day, the sales and bills; a grid of the week's days by hour, darker where
  an average such day had more bills, only the hours the business had a bill in.
- Nothing to show, a refusal or a failure: the one message centred in the table's part (Try again when it helps).

## Each device
Large screen and tablet: the cards in one row over the table (or the grid). Phone: the cards two by two, the rows as one
list with its sort picker and "12 of 40", scrolling inside itself; the grid scrolls inside its part when the hours do not
fit. The page itself never scrolls.

## Known limits
- Margin watch on dishes, a stock variance check and expiry alerts were agreed but need recipes or a decision first
  (future-features.md).
- The occasion dates are the tabular Hijri calendar's, which can be a day from the moon seen in a country.
- A forecast needs history: a new business sees "Too new to forecast" for its first week and "Rough" for its first year.
- Not yet checked on the real screen with `scripts/ui-sweep.js` (STRICT SCREEN RULES 15, 29): it needs the development
  database with sales on it.
- The Syriac and Kurdish words are first drafts and must be checked by a native speaker.
