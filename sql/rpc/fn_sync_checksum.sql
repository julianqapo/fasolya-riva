-- fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[]) RETURNS text
--
-- RUNS ON:   both
-- PURPOSE:   WHAT THE TWO SERVERS COMPARE (SYNC HEALTH RULE, SYNC BARRIER step 4): the business's number of rows in one synced
--            table, as text. The same number on both servers means no row was lost on the way (owner, 2026-12-06, 0240).
--            Why only the count: the queue already proves that everything sent arrived (it goes in order, stops at a row
--            the cloud refuses, and is marked done only once the cloud saved it); the count adds what the queue cannot see,
--            a row that never entered it. Example: an update forgets a new table's queue trigger; months of rows stay on
--            the shop PC, and the count says so before "Move back to the cloud" makes the cloud the only copy.
--            What it no longer sees: a row on both sides with different values (e.g. 50,000 on the PC, 5,000 on the cloud);
--            that needs a bug in the sync itself, and the owner chose this over a size limit.
--            (Replaced 0240: '<count>:<md5 of every row>', one text per table, at most 1 GB, about 1.7 million order lines,
--            and up to 55 seconds on the cloud; a shop past that could never move back to the cloud.)
-- INPUTS:    the synced table, the business, the shared column list (kept so older callers still work; no longer read)
-- OUTPUT:    the row count, as text
-- TABLES:    that table (read)
-- LOCKS:     none (a read)
-- CHECKS:    none
-- CALLED BY: finish_sync_comparison and sync_barrier_compare (local), get_sync_checksum (cloud), none of them called since
--            2026-12-19 (owner: no count against the cloud, SYNC HEALTH RULE, SYNC BARRIER step 4)
-- ACCESS:    SECURITY DEFINER (0128), granted only to fasolya_local_server, never to logins (it returns only a count).
--            SET search_path = ''.
--            Why its own rights: the shop PC's role may not write any table itself (WRITE-FLOW RULE); with the caller's
--            rights every call from it was refused (permission denied).
-- ERRORS:    none

CREATE FUNCTION public.fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[])
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_out text;
BEGIN
  EXECUTE pg_catalog.format('SELECT pg_catalog.count(*)::text FROM public.%I WHERE id_business = $1', p_table)
    INTO v_out USING p_id_business;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_sync_checksum(text, bigint, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_checksum(text, bigint, text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_sync_checksum(text, bigint, text[]) TO fasolya_local_server;
