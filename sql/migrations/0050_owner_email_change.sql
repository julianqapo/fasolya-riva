-- 0050_owner_email_change
--
-- RUNS ON: cloud
-- WHAT:    The owner can change the business's login email (OWNER EMAIL CHANGE RULE): the type email_change_status, the
--          table business_email_change, request_email_change, confirm_email_change, and the hourly job expires requests
--          not confirmed within their hour.
-- WHY:     Nothing changed business.email when the owner's email changed (attack plan round 2, G4). Example: Riva moves
--          from riva@rivacafe.com to riva@gmail.com; she was locked out of her restaurant, and whoever later got the old
--          address became its owner.
-- MATCHES: sql/tables/business_email_change.sql, sql/rpc/request_email_change.sql, confirm_email_change.sql,
--          run_cloud_hourly_jobs.sql

CREATE TYPE public.email_change_status AS ENUM ('pending', 'expired', 'verified');   -- business_email_change

CREATE TABLE public.business_email_change (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  id_staff    bigint       NOT NULL,
  new_email   varchar(320) NOT NULL,
  status      public.email_change_status NOT NULL DEFAULT 'pending',
  expires_at  timestamptz  NOT NULL,
  verified_at timestamptz  NULL,
  created_at  timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  updated_at  timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_email_change_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_email_change_id_key UNIQUE (id),
  CONSTRAINT business_email_change_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_email_change_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_email_change_verified_check CHECK ((status = 'verified') = (verified_at IS NOT NULL)),
  CONSTRAINT business_email_change_email_check
    CHECK (new_email = pg_catalog.lower(pg_catalog.btrim(new_email)) AND new_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);
CREATE UNIQUE INDEX business_email_change_one_pending ON public.business_email_change (id_business) WHERE status = 'pending';
ALTER TABLE public.business_email_change ENABLE ROW LEVEL SECURITY;

CREATE FUNCTION public.request_email_change(p_request_key uuid, p_new_email text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_email text := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_new_email, '')));
  v_auth_at double precision; v_exp timestamptz;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  -- the owner's own Supabase login with the password typed again just now (a POS login has no amr): someone holding
  -- an unlocked phone cannot change the email
  SELECT pg_catalog.max((a ->> 'timestamp')::double precision) INTO v_auth_at
    FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
   WHERE a ->> 'method' = 'password';
  IF auth.uid() IS NULL OR v_auth_at IS NULL OR pg_catalog.to_timestamp(v_auth_at) < pg_catalog.now() - interval '10 minutes' THEN
    PERFORM public.fn_raise('REAUTH_NEEDED', 'type your password again first', 'staff', l.o_id_staff);
  END IF;
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'request_email_change', pg_catalog.jsonb_build_object('e', pg_catalog.md5(v_email)));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.char_length(v_email) > 320 OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'type a valid email', 'business_email_change', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND email = v_email) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this is already the business''s email', 'business', l.o_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  -- a newer request replaces the open one (compare-and-set), so only the newest can be confirmed
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND status = 'pending';
  v_exp := pg_catalog.now() + interval '1 hour';
  INSERT INTO public.business_email_change (id_business, id_staff, new_email, expires_at)
  VALUES (l.o_id_business, l.o_id_staff, v_email, v_exp) RETURNING id INTO v_id;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_email_change', v_id, 'insert', pg_catalog.jsonb_build_object('email_change', 'requested'), l.o_id_staff, NULL);
  END IF;
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id, 'expires_at', v_exp));
END
$$;
ALTER FUNCTION public.request_email_change(uuid, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_email_change(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_email_change(uuid, text) TO authenticated;

CREATE FUNCTION public.confirm_email_change(p_id_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_email text; v_ok timestamptz; v_biz bigint; r record;
BEGIN
  SELECT pg_catalog.lower(u.email), u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = auth.uid();
  SELECT id_business INTO v_biz FROM public.business_email_change WHERE id = p_id_request;
  IF v_email IS NULL OR v_ok IS NULL OR v_biz IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'email change not found', 'business_email_change', p_id_request);
  END IF;
  PERFORM public.fn_block_on_lockdown(v_biz);   -- the business lock, and BUSINESS_CLOSED
  SELECT * INTO r FROM public.business_email_change WHERE id_business = v_biz AND id = p_id_request FOR UPDATE;
  IF r.new_email <> v_email THEN
    PERFORM public.fn_raise('NOT_FOUND', 'email change not found', 'business_email_change', p_id_request);
  END IF;
  IF r.status = 'verified' AND EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND email = v_email) THEN
    RETURN pg_catalog.jsonb_build_object('email_changed', true);   -- a retry after success
  END IF;
  IF r.status <> 'pending' OR r.expires_at <= pg_catalog.now() THEN
    PERFORM public.fn_raise('CHANGE_NOT_PENDING', 'this email change expired or was replaced: ask again', 'business_email_change', p_id_request);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  UPDATE public.business SET email = v_email WHERE id = v_biz;
  UPDATE public.business_email_change SET status = 'verified', verified_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = v_biz AND id = p_id_request;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(v_biz, 'business', v_biz, 'update', pg_catalog.jsonb_build_object('email_change', 'verified'), r.id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('email_changed', true);
END
$$;
ALTER FUNCTION public.confirm_email_change(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.confirm_email_change(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_email_change(bigint) TO authenticated;

CREATE OR REPLACE PROCEDURE public.run_cloud_hourly_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; c record;
BEGIN
  -- OWNER EMAIL CHANGE RULE: a request not confirmed within its hour shows 'expired' (confirm_email_change already
  -- refuses it after expires_at; this keeps the status true)
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE status = 'pending' AND expires_at <= pg_catalog.now();
  COMMIT;
  -- CUSTOMER ACCOUNT DELETION RULE step 2, cloud mode: each cloud-mode business erases its own delivery records of
  -- deleted customers, one business at a time, each erase in its own transaction
  FOR b IN SELECT id FROM public.business WHERE sync_type = 'cloud' AND closed_at IS NULL ORDER BY id LOOP
    FOR c IN SELECT DISTINCT t.id_customer FROM public.customer_order_tracking t JOIN public.customer cu ON cu.id = t.id_customer AND cu.is_deleted
              WHERE t.id_business = b.id AND t.status IN ('delivered', 'picked_up', 'cancelled')
                AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
                AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL) LOOP
      PERFORM public.erase_customer_delivery_data(b.id, c.id_customer);
      COMMIT;
    END LOOP;
  END LOOP;
END
$$;
REVOKE ALL ON PROCEDURE public.run_cloud_hourly_jobs() FROM PUBLIC;
