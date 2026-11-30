-- 0156_live_updates_wakeup
--
-- RUNS ON: local
-- WHAT:    fn_sync_enqueue's wake-up (NOTIFY on channel sync_queue) names the table and the kind of change:
--          {"id_business": …, "table": …, "op": "INSERT" | "UPDATE" | "DELETE"}, never the row. Before, it carried
--          the business id only.
-- WHY:     The local server's live updates (CLAUDE.md section 2, Local server jobs: "from LISTEN/NOTIFY") must know
--          which table changed, to tell only the screens that show it. Example: the waiter sends a burger and the
--          kitchen tablet must show it without anyone reloading. The sync worker still learns the business from the
--          same message.
--          Never the row: any session on the database may LISTEN to any channel, and a synced row can be a staff
--          member or a customer's debt. Postgres sends one copy per transaction of each distinct payload, so a send
--          with ten lines wakes the screens once per table, not ten times.
-- MATCHES: sql/triggers/fn_sync_enqueue.sql
CREATE OR REPLACE FUNCTION public.fn_sync_enqueue()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_row jsonb := CASE WHEN TG_OP = 'DELETE' THEN pg_catalog.to_jsonb(OLD) ELSE pg_catalog.to_jsonb(NEW) END;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock((v_row ->> 'id_business')::bigint);
  INSERT INTO public.sync_queue (id_business, table_name, record_id, op, payload, next_attempt_at)
  VALUES ((v_row ->> 'id_business')::bigint, TG_TABLE_NAME, (v_row ->> 'id')::bigint,
          CASE WHEN TG_OP = 'DELETE' THEN 'delete'::public.sync_op ELSE 'upsert'::public.sync_op END, v_row, pg_catalog.now());
  PERFORM pg_catalog.pg_notify('sync_queue', pg_catalog.jsonb_build_object('id_business', (v_row ->> 'id_business')::bigint,
    'table', TG_TABLE_NAME, 'op', TG_OP)::text);
  RETURN NULL;
END
$$;
