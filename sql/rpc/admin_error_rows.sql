-- admin_error_rows(p_error_code text, p_id_business bigint, p_period text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's window for one line of the error table (admin_list_errors): the newest 20 rows of that error
--            code at that business in that period, with what the developer needs to find the cause (which server wrote it,
--            the message, the details: the function and its inputs, the row it was about).
--            Example: INVALID_VALUE at Riva; the rows show record_payment was called with p_amount = -5000 from her shop PC.
-- INPUTS:    p_error_code   the code of the line
--            p_id_business  its business; NULL for the errors of no business (a customer's own account: id_business 0)
--            p_period       '24h' | '7d' | '30d', as the table
-- OUTPUT:    [{id, created_at, severity, origin ('local' | 'cloud'), message, details, table_name, row_id}] newest first, at
--            most 20 (system_error_log's error_message, error_details and record_id under those names)
-- TABLES:    system_error_log (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); a code of 1 to 50 characters and a known period (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. Developer data (DEVELOPER ONLY):
--            Fasolya's own team, never a business login. The log never holds passwords, tokens, phones or addresses
--            (system_error_log's rules), so nothing here needs hiding.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_error_rows(p_error_code text, p_id_business bigint, p_period text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  IF pg_catalog.char_length(COALESCE(p_error_code, '')) NOT BETWEEN 1 AND 50 OR p_period IS NULL OR p_period NOT IN ('24h', '7d', '30d') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an error code of 1 to 50 characters and a known period', NULL, NULL);
  END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'created_at', e.created_at, 'severity', e.severity,
            'origin', e.origin, 'message', e.error_message, 'details', e.error_details, 'table_name', e.table_name, 'row_id', e.record_id)
            ORDER BY e.created_at DESC, e.id DESC)
    FROM (SELECT * FROM public.system_error_log x
           WHERE x.error_code = p_error_code AND x.id_business = COALESCE(p_id_business, 0)
             AND x.created_at >= pg_catalog.now() - CASE p_period WHEN '24h' THEN interval '24 hours' WHEN '7d' THEN interval '7 days' ELSE interval '30 days' END
           ORDER BY x.created_at DESC, x.id DESC LIMIT 20) e), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_error_rows(text, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_error_rows(text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_error_rows(text, bigint, text) TO authenticated;
