-- list_expenses(p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Expenses table (TABLE READ RULE): the money the business paid out, sorted, counted and paged here, 50 a
--            page. A cancelled expense stays, marked cancelled; the row that cancels it (its reversal, REVERSAL RULE) is
--            never shown. Read by the same people expenditure's read policy lets in (FINANCE READ RULE: the owner,
--            view_reports, expenses, cancel_expense).
-- INPUTS:    p_sort        the column: 'date', 'kind', 'recipient', 'method' or 'amount'
--            p_descending  true = newest, largest or last letter first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, id_type, kind, amount, id_currency, method, recipient, note, cancelled, created_at}],
--             "total": every expense, "month": what this calendar month's expenses not cancelled come to}
--            amount in its own currency; month in the base currency; the month in the business's time zone
-- TABLES:    expenditure, expenditure_type, business (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner, view_reports, expenses or cancel_expense (NO_PERMISSION, FINANCE READ RULE); a
--            known sort and an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Expenses (shared/services/supabase/expenses.ts, page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_expenses(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_from timestamptz; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  -- the same people expenditure's read policy lets in (FINANCE READ RULE)
  IF NOT (public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'expenses')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'cancel_expense')) THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission view_reports, expenses or cancel_expense needed to read expenses', 'staff', l.o_id_staff);
  END IF;
  IF p_sort IS NULL OR p_sort NOT IN ('date', 'kind', 'recipient', 'method', 'amount') OR p_descending IS NULL
     OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the start of this calendar month where the business is
  SELECT pg_catalog.date_trunc('month', pg_catalog.now() AT TIME ZONE b.timezone) AT TIME ZONE b.timezone INTO v_from
    FROM public.business b WHERE b.id = l.o_id_business;

  WITH shown AS (   -- the expenses themselves: a reversal row is not an expense, it marks its original cancelled
    SELECT e.id, e.id_expenditure_type AS id_type, t.name AS kind, e.amount, e.amount_in_base_currency AS base, e.id_currency,
           e.payment_method AS method, e.recipient_name AS recipient, e.note, e.created_at,
           EXISTS (SELECT 1 FROM public.expenditure r WHERE r.id_business = e.id_business AND r.id_reversed_transaction = e.id) AS cancelled
      FROM public.expenditure e
      JOIN public.expenditure_type t ON t.id_business = e.id_business AND t.id = e.id_expenditure_type
     WHERE e.id_business = l.o_id_business AND e.id_reversed_transaction IS NULL
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'kind' THEN kind WHEN 'recipient' THEN NULLIF(recipient, '') WHEN 'method' THEN method::text END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'kind' THEN kind WHEN 'recipient' THEN NULLIF(recipient, '') WHEN 'method' THEN method::text END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'amount' THEN base END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'amount' THEN base END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'date' THEN created_at END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'date' THEN created_at END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'id_type', id_type, 'kind', kind, 'amount', amount,
              'id_currency', id_currency, 'method', method, 'recipient', recipient, 'note', note, 'cancelled', cancelled, 'created_at', created_at) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'month', (SELECT COALESCE(pg_catalog.sum(base), 0) FROM shown WHERE NOT cancelled AND created_at >= v_from))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_expenses(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_expenses(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_expenses(text, boolean, integer) TO authenticated;
