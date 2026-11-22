-- fn_block_on_lockdown(p_id_business bigint) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   The first step of every write, on both servers: takes THE business lock
--            (pg_advisory_xact_lock(id_business), LOCK NAMES), so the writes of one business run
--            one at a time and can never deadlock, then refuses the write when the business may
--            not change: closed (CLOSED BUSINESS RULE), or, on the local server only, locked for a
--            switch to cloud, already switched to cloud, or replaced by a newer server (SYNC
--            BARRIER, ONE ACTIVE SERVER RULE).
-- INPUTS:    p_id_business  the business of the write (from the login, the row, or a job's input)
-- OUTPUT:    nothing.
-- TABLES:    business (read), business_sync (read, local server)
-- LOCKS:     the business lock (advisory, transaction). Nothing else: it reads without row locks,
--            because every writer of these flags takes the same business lock first.
-- CHECKS:    business exists (NOT_FOUND); not closed (BUSINESS_CLOSED); local: not in lockdown and
--            not switched to cloud (SYNC_LOCKDOWN), not replaced (SERVER_REPLACED).
-- CALLED BY: fn_staff_login and every other write function first; the trigger fn_block_on_lockdown()
--            on every synced table (backstop).
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    NOT_FOUND, BUSINESS_CLOSED, SYNC_LOCKDOWN, SERVER_REPLACED.

CREATE FUNCTION public.fn_block_on_lockdown(p_id_business bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_closed  timestamptz;
  v_type    public.sync_type;
  v_sync    public.business_sync%ROWTYPE;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT closed_at, sync_type INTO v_closed, v_type FROM public.business WHERE id = p_id_business;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF v_closed IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;
  IF pg_catalog.current_setting('app.origin', true) = 'local' THEN
    SELECT * INTO v_sync FROM public.business_sync WHERE id_business = p_id_business;
    IF v_sync.is_replaced THEN
      PERFORM public.fn_raise('SERVER_REPLACED',
        pg_catalog.format('this server was replaced for business %s', p_id_business), 'business_sync', p_id_business);
    END IF;
    IF v_sync.is_lockdown_mode OR v_type = 'cloud' THEN
      PERFORM public.fn_raise('SYNC_LOCKDOWN',
        pg_catalog.format('business %s is switching to cloud, or has switched', p_id_business), 'business_sync', p_id_business);
    END IF;
  END IF;
END
$$;
ALTER FUNCTION public.fn_block_on_lockdown(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_block_on_lockdown(bigint) FROM PUBLIC;
