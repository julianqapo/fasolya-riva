-- fn_bill_prints(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   BILL PRINT RULE: what the bills printer prints next: the bills and receipts that wait (reservation.bill_print_at,
--            receipt_print_at), oldest first, at most 20 a call, each with everything its paper shows: the business's name,
--            the table, when it opened and closed, the dishes (one line per dish and price, quantities added up, with
--            what they come to), the total, the discount, what is left to pay, and how it was settled: payments by method
--            and currency, change given back, money back, what was forgiven, the debt with the name of the customer who
--            owes it (never their phone), debt paid back, tips. Cancelled rows and the rows that cancel them add up to
--            nothing and are left out. Nothing when the business has no bills printer.
-- INPUTS:    the business (from the caller: the shop PC's own, or the server login's on the cloud)
-- OUTPUT:    {"printer": {"hardware_id", "name", "paper_mm"} or null,
--             "bills": [{"id_reservation", "kind": "bill" | "receipt", "since", "place", "order_type", "business",
--                        "opened_at", "closed_at", "currency": {"code", "symbol", "decimal_places"} (the base currency),
--                        "total", "final_total", "paid", "lines": [{"product", "quantity", "price", "amount"}],
--                        "money": [{"type", "method", "change", "amount", "currency": {…}, "customer"}]}]}
--            amounts in the smallest unit of their currency (the bill's in the base currency), as the tables keep them
-- TABLES:    printer, reservation, reservation_order, product, reservation_transaction, currency, business_customer, place,
--            business (read)
-- LOCKS:     none: a read; marking is compare-and-set on the time it waits since (mark_bill_printed)
-- CHECKS:    none (internal)
-- CALLED BY: list_bill_prints (the shop PC's own role), list_bill_prints_cloud (cloud mode with a shop PC)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_bill_prints(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH pr AS (
    SELECT hardware_id, name, paper_mm FROM public.printer WHERE id_business = p_id_business AND prints_bills
  ), waiting AS (
    SELECT r.*, CASE WHEN r.receipt_print_at IS NOT NULL THEN 'receipt' ELSE 'bill' END AS kind,
           COALESCE(r.receipt_print_at, r.bill_print_at) AS since
      FROM public.reservation r
     WHERE r.id_business = p_id_business AND (r.bill_print_at IS NOT NULL OR r.receipt_print_at IS NOT NULL)
       AND EXISTS (SELECT 1 FROM pr)
     ORDER BY COALESCE(r.receipt_print_at, r.bill_print_at), r.id
     LIMIT 20
  )
  SELECT pg_catalog.jsonb_build_object(
    'printer', (SELECT pg_catalog.to_jsonb(pr) FROM pr),
    'bills', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_reservation', w.id, 'kind', w.kind, 'since', w.since, 'order_type', w.order_type,
      'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = w.id_business AND pl.id = w.id_place),
      'business', (SELECT b.name FROM public.business b WHERE b.id = w.id_business),
      'opened_at', w.created_at, 'closed_at', w.discharged_at,
      'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places)
                     FROM public.currency c WHERE c.id_business = w.id_business AND c.is_base),
      'total', w.total, 'final_total', w.final_total, 'paid', w.paid,
      -- one line per dish and price; "amount" adds each row's own rounding, so the lines add up to the total exactly
      'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell,
                  'amount', x.amount) ORDER BY x.first)
                FROM (SELECT o.id_product, o.price_sell, pg_catalog.sum(o.quantity) AS q, pg_catalog.sum(pg_catalog.round(o.quantity * o.price_sell)) AS amount,
                             pg_catalog.min(o.id) AS first
                        FROM public.reservation_order o
                       WHERE o.id_business = w.id_business AND o.id_reservation = w.id AND NOT o.is_deleted
                       GROUP BY o.id_product, o.price_sell) x
                JOIN public.product p ON p.id_business = w.id_business AND p.id = x.id_product), '[]'::jsonb),
      -- a cancelled row and the row that cancels it share type, method, currency and customer, so they add up to 0
      'money', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('type', m.type, 'method', m.payment_method, 'change', m.is_change,
                  'amount', m.amount,
                  'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places)
                                 FROM public.currency c WHERE c.id_business = w.id_business AND c.id = m.id_currency),
                  'customer', (SELECT bc.name FROM public.business_customer bc WHERE bc.id_business = w.id_business AND bc.id = m.id_business_customer))
                  ORDER BY m.first)
                FROM (SELECT t.type, t.payment_method, t.is_change, t.id_currency, t.id_business_customer,
                             pg_catalog.sum(t.amount) AS amount, pg_catalog.min(t.id) AS first
                        FROM public.reservation_transaction t
                       WHERE t.id_business = w.id_business AND t.id_reservation = w.id
                       GROUP BY t.type, t.payment_method, t.is_change, t.id_currency, t.id_business_customer
                      HAVING pg_catalog.sum(t.amount) <> 0) m), '[]'::jsonb)
    ) ORDER BY w.since, w.id) FROM waiting w), '[]'::jsonb))
$$;
ALTER FUNCTION public.fn_bill_prints(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_prints(bigint) FROM PUBLIC;
