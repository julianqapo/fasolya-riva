-- 0148_customer_photo
--
-- RUNS ON: cloud
-- WHAT:    The customer's picture (owner, 2026-11-27): every account starts with Fasolya's own illustration ('default');
--          the customer can upload their own photo ('own') or choose none ('none': their initials).
--          - customer.photo_choice and customer.photo_path, with their table rules (a known choice; a path only with
--            'own', in the customer's own folder, a WebP; a deleted account keeps no photo);
--          - the private bucket 'customer-photos' (1 MB, WebP only) and its policies: each customer reads and writes only
--            their own folder (named by their login id);
--          - set_my_photo (new); get_my_profile gives the choice and path; delete_customer_account erases them;
--            register_customer gives a reopened account the default picture again.
-- WHY:     The customer app is built exactly as designed: the Account page, the phone's Account tab and the top bar show
--          the customer's picture. Example: Lana uploads her photo; it shows on her Account tab on every device she signs
--          in on, and nobody else can open the file.
-- SAFE:    Two new columns: photo_choice has a default, so every existing row gets 'default'; the CHECKs are NOT VALID
--          (SAFE CONSTRAINT RULE) though no old row breaks them. The customer table is cloud only (never synced). The
--          bucket and its policies are made only where Supabase Storage exists.
-- MATCHES: sql/tables/customer.sql, sql/rpc/set_my_photo.sql, sql/rpc/get_my_profile.sql, sql/rpc/delete_customer_account.sql,
--          sql/rpc/register_customer.sql; sql/RULES.md CUSTOMER PHOTO RULE

-- sql/tables/customer.sql
ALTER TABLE public.customer ADD COLUMN photo_choice text DEFAULT 'default';
ALTER TABLE public.customer ADD COLUMN photo_path text;
ALTER TABLE public.customer ADD CONSTRAINT customer_photo_choice_not_null CHECK (photo_choice IS NOT NULL) NOT VALID;
ALTER TABLE public.customer ADD CONSTRAINT customer_photo_choice_check CHECK (photo_choice IN ('default', 'own', 'none')) NOT VALID;
ALTER TABLE public.customer ADD CONSTRAINT customer_photo_path_check CHECK ((photo_choice = 'own') = (photo_path IS NOT NULL)
  AND (photo_path IS NULL OR photo_path ~ ('^' || id::text || '/[0-9a-f-]{36}\.webp$'))) NOT VALID;
ALTER TABLE public.customer ADD CONSTRAINT customer_erased_photo_check CHECK (NOT is_deleted OR photo_path IS NULL) NOT VALID;

-- the bucket: private, 1 MB, WebP only; each customer only in their own folder (Supabase only)
DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.buckets') IS NOT NULL THEN
    INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    VALUES ('customer-photos', 'customer-photos', false, 1048576, ARRAY['image/webp']) ON CONFLICT (id) DO NOTHING;
  END IF;
  IF pg_catalog.to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE $p$CREATE POLICY customer_photos_read_own ON storage.objects FOR SELECT TO authenticated
      USING (bucket_id = 'customer-photos' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text)$p$;
    EXECUTE $p$CREATE POLICY customer_photos_write_own ON storage.objects FOR INSERT TO authenticated
      WITH CHECK (bucket_id = 'customer-photos' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text)$p$;
    EXECUTE $p$CREATE POLICY customer_photos_delete_own ON storage.objects FOR DELETE TO authenticated
      USING (bucket_id = 'customer-photos' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text)$p$;
  END IF;
END $$;

-- sql/rpc/set_my_photo.sql
CREATE FUNCTION public.set_my_photo(p_choice text, p_path text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  IF p_choice IS NULL OR p_choice NOT IN ('default', 'own', 'none') OR (p_choice = 'own') <> (p_path IS NOT NULL)
     OR (p_path IS NOT NULL AND p_path !~ ('^' || v_me::text || '/[0-9a-f-]{36}\.webp$')) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'default, own with a file in your own folder, or none', NULL, NULL);
  END IF;
  -- the file check only when a file is named: the statement is planned only then (a database without Supabase Storage,
  -- such as the local test one, still runs the other choices)
  IF p_path IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'customer-photos' AND o.name = p_path) THEN
      PERFORM public.fn_raise('PHOTO_NOT_UPLOADED', 'the photo has not arrived; upload it again', NULL, NULL);
    END IF;
  END IF;
  UPDATE public.customer SET photo_choice = p_choice, photo_path = p_path WHERE id = v_me;
  RETURN pg_catalog.jsonb_build_object('photo_choice', p_choice, 'photo_path', p_path);
END
$$;
ALTER FUNCTION public.set_my_photo(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_photo(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_photo(text, text) TO authenticated;

-- sql/rpc/get_my_profile.sql
CREATE OR REPLACE FUNCTION public.get_my_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id', c.id, 'name', c.name, 'email', c.email, 'nickname', c.nickname,
            'theme_id', c.theme_id, 'color_mode', c.color_mode,
            'photo_choice', c.photo_choice, 'photo_path', c.photo_path) FROM public.customer c WHERE c.id = v_me);
END
$$;
ALTER FUNCTION public.get_my_profile() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;

-- sql/rpc/delete_customer_account.sql
CREATE OR REPLACE FUNCTION public.delete_customer_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  -- FINISHED ORDER (0102): its step is finished AND its bill is closed. Why: staff mark a delivery delivered before the
  -- cashier closes the bill; deleting in between erased the phone and address of a customer who still owed it.
  IF EXISTS (SELECT 1 FROM public.customer_order_tracking t WHERE t.id_customer = v_me
               AND (t.status IS NULL OR t.status NOT IN ('delivered', 'picked_up', 'cancelled')
                    OR EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation
                                 AND NOT r.is_discharged))) THEN
    PERFORM public.fn_raise('ORDER_ACTIVE', 'You have an order in progress. You can delete your account once it is finished.', NULL, NULL);
  END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NULL;
  -- a wish someone already gifted expires too: a deleted account receives nothing, and the gifter is not charged
  UPDATE public.reservation_order_pending SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL,
         updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL;
  -- GIFT WISH RULE (0108): a gift they made, not on a bill yet, goes back to open. One already on a bill (approved on the
  -- shop PC, the cloud not told yet) keeps its gifter, as in fn_discharge_join_row (0103): cleared, someone else could gift
  -- it again while the gifter's table pays for it.
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_customer_gifter = v_me AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id);
  UPDATE public.reservation_order_pending SET delivery_phone = '[erased]', delivery_address = '[erased]'
   WHERE id_customer = v_me AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL);
  DELETE FROM public.customer_contact WHERE id_customer = v_me;
  DELETE FROM public.customer_location WHERE id_customer = v_me;
  DELETE FROM public.customer_favourite_business WHERE id_customer = v_me;   -- BUSINESS DIRECTORY RULE (0119)
  DELETE FROM public.customer_block WHERE v_me IN (id_customer_blocker, id_customer_blocked);
  DELETE FROM public.customer_push_subscription WHERE id_customer = v_me;
  UPDATE public.customer SET name = NULL, email = NULL, nickname = NULL, theme_id = NULL, photo_choice = 'none', photo_path = NULL,
         is_deleted = true, deleted_at = pg_catalog.now()
   WHERE id = v_me;
  -- ONE LOGIN TWO APPS RULE (0080): the same login may own a business (business.email is kept in lowercase); keep it then
  RETURN pg_catalog.jsonb_build_object('deleted', true, 'delete_login', NOT EXISTS (
    SELECT 1 FROM public.business WHERE email = pg_catalog.lower(auth.jwt() ->> 'email')));
END
$$;
ALTER FUNCTION public.delete_customer_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_customer_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_account() TO authenticated;

-- sql/rpc/register_customer.sql
CREATE OR REPLACE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, auth.jwt() ->> 'email', p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email, name = EXCLUDED.name, nickname = EXCLUDED.nickname, theme_id = NULL, photo_choice = 'default', photo_path = NULL,
     color_mode = 'system', is_deleted = false, deleted_at = NULL, created_at = pg_catalog.now()
   WHERE public.customer.is_deleted;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;
