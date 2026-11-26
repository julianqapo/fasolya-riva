-- 0115_subscription_price
--
-- RUNS ON: cloud
-- WHAT:    SUBSCRIPTION RULE: the real monthly price. The plan 'regular' costs 15 US dollars a month: fee 1500, in the
--          smallest unit of its currency (cents), like every money amount (CURRENCY RULE). Replaces the placeholder of
--          0114 (25,000 IQD).
-- WHY:     Owner's decision, 2026-11-25: "monthly fee will be in usd, it will be 15$". The payment provider is probably
--          Stripe, which counts US dollars in cents, so the billing Edge Function passes the provider's amount as it is.
--          No business has paid yet, so no receipt is touched. The free months already saved keep the currency they were
--          saved with (IQD, fee 0): receipts are append-only, and a free month's currency means nothing.
-- MATCHES: sql/tables/subscription_plan.sql (fee in the smallest unit); sql/RULES.md SUBSCRIPTION RULE; pending-issues.md
--          (the "price is a placeholder" entry removed)

UPDATE public.subscription_plan SET fee = 1500, currency_code = 'USD' WHERE name = 'regular';
