-- 0240_sync_compares_counts
--
-- RUNS ON: both
-- WHAT:    fn_sync_checksum answers the business's row count of the table, no longer a hash of every row. The daily
--          comparison and the move back to the cloud (SYNC BARRIER step 4) compare it as before, unchanged.
-- WHY:     Owner, 2026-12-06: the queue already proves everything sent arrived (in order, stops at a refused row, done only
--          once the cloud saved it); the count adds a row that never entered the queue. The hash was one text per table, at
--          most 1 GB (about 1.7 million order lines) and up to 55 seconds on the cloud. Example: Riva sells 1,500 dishes a
--          day; after three years "Move back to the cloud" could never finish. A count takes well under a second.
--          Given up: a row on both sides with different values is no longer seen.
-- SAFE:    The same function, inputs and output type. Both servers must run it to agree: the cloud first, then each shop PC
--          with its update; until a shop PC is updated its comparison reports a difference (a log line, and a move back
--          refused until it is updated). Before launch there are no shop PCs.
-- MATCHES: sql/rpc/fn_sync_checksum.sql

-- rpc/fn_sync_checksum.sql
CREATE OR REPLACE FUNCTION public.fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[])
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
