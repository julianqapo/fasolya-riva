-- 0066_debt_confirmation
--
-- RUNS ON: cloud
-- WHAT:    DEBT CONFIRMATION RULE: the customer confirms or denies every debt a business puts on their app account.
--          - table debt_confirmation (cloud only): one question per positive 'debt' row on an app customer, its answer.
--          - trigger trg_reservation_transaction_debt_confirmation (AFTER INSERT ON reservation_transaction, cloud only):
--            adds the pending question; it runs for sync pushes too.
--          - answer_debt (the customer's final answer) and list_my_debts (the customer's "My debts", the only way a
--            customer sees debts).
--          - read rules: the customer their own rows; staff with take_payment, manage_customers or corrections; the
--            business's active local server. Added to the Realtime publication, so the owner's screen and the
--            customer's app update at once.
-- WHY:     In hybrid mode the shop's PC is the source of truth and the cloud saves its rows as sent, so someone who opens
--          the PC's database can write a debt by hand on any app customer (pending-issues #1, now removed). Example: at
--          night someone puts Ali's 50,000 IQD bill on Sara's account; it syncs. Now Sara's app asks her to confirm it,
--          she denies, and Riva sees "Sara denies this debt". The answer lives here, never on the debt row: that row
--          belongs to the business and the PC could fake a field on it. Nothing in the business's books changes.
-- MATCHES: sql/tables/debt_confirmation.sql, sql/triggers/fn_reservation_transaction_debt_confirmation.sql,
--          sql/rpc/answer_debt.sql, sql/rpc/list_my_debts.sql, sql/RULES.md DEBT CONFIRMATION RULE, REALTIME RULE

-- tables/debt_confirmation.sql
CREATE TABLE public.debt_confirmation (
  id                          bigserial   NOT NULL,
  id_business                 bigint      NOT NULL,
  id_reservation_transaction  bigint      NOT NULL,
  id_customer                 uuid        NOT NULL,
  status                      varchar(10) NOT NULL DEFAULT 'pending',
  created_at                  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  answered_at                 timestamptz NULL,
  CONSTRAINT debt_confirmation_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT debt_confirmation_debt_key UNIQUE (id_business, id_reservation_transaction),
  CONSTRAINT debt_confirmation_debt_fkey FOREIGN KEY (id_business, id_reservation_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT debt_confirmation_status_check CHECK (status IN ('pending', 'confirmed', 'denied')),
  CONSTRAINT debt_confirmation_answered_check CHECK ((status = 'pending') = (answered_at IS NULL))
);

CREATE INDEX debt_confirmation_customer_idx ON public.debt_confirmation (id_customer, created_at);
ALTER TABLE public.debt_confirmation ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.debt_confirmation TO authenticated;
CREATE POLICY debt_confirmation_self_read ON public.debt_confirmation FOR SELECT TO authenticated USING (id_customer = auth.uid());
CREATE POLICY debt_confirmation_staff_read ON public.debt_confirmation FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['take_payment', 'manage_customers', 'corrections'])));
CREATE POLICY debt_confirmation_server_read ON public.debt_confirmation FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_server_business()));

-- triggers/fn_reservation_transaction_debt_confirmation.sql
CREATE FUNCTION public.fn_reservation_transaction_debt_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid;
BEGIN
  SELECT bc.id_customer INTO v_app FROM public.business_customer bc WHERE bc.id_business = NEW.id_business AND bc.id = NEW.id_business_customer;
  IF v_app IS NOT NULL AND EXISTS (SELECT 1 FROM public.customer c WHERE c.id = v_app AND NOT c.is_deleted) THEN
    INSERT INTO public.debt_confirmation (id_business, id_reservation_transaction, id_customer)
    VALUES (NEW.id_business, NEW.id, v_app) ON CONFLICT (id_business, id_reservation_transaction) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_confirmation() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_confirmation() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_debt_confirmation AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_confirmation();

-- rpc/answer_debt.sql
CREATE FUNCTION public.answer_debt(p_id_business bigint, p_id_debt_confirmation bigint, p_confirm boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_status text; v_new text;
BEGIN
  v_me := public.fn_customer_login();
  IF p_confirm IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'confirm or deny', 'debt_confirmation', p_id_debt_confirmation); END IF;
  SELECT status INTO v_status FROM public.debt_confirmation
   WHERE id_business = p_id_business AND id = p_id_debt_confirmation AND id_customer = v_me FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'debt not found', 'debt_confirmation', p_id_debt_confirmation); END IF;
  v_new := CASE WHEN p_confirm THEN 'confirmed' ELSE 'denied' END;
  IF v_status = 'pending' THEN
    UPDATE public.debt_confirmation SET status = v_new, answered_at = pg_catalog.now()
     WHERE id_business = p_id_business AND id = p_id_debt_confirmation;
  ELSIF v_status <> v_new THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', 'you already answered this debt', 'debt_confirmation', p_id_debt_confirmation);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_confirmation, 'status', v_new);
END
$$;
ALTER FUNCTION public.answer_debt(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_debt(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_debt(bigint, bigint, boolean) TO authenticated;

-- rpc/list_my_debts.sql
CREATE FUNCTION public.list_my_debts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_business', d.id_business, 'business_name', b.name,
             'id_reservation', t.id_reservation, 'amount', t.amount_in_base_currency,
             'still_owed', public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer),
             'currency', c.code, 'status', d.status, 'created_at', d.created_at, 'answered_at', d.answered_at)
             ORDER BY d.created_at DESC, d.id DESC)
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
      JOIN public.business b ON b.id = d.id_business
      JOIN public.currency c ON c.id_business = d.id_business AND c.is_base
     WHERE d.id_customer = v_me), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_debts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debts() TO authenticated;

-- REALTIME RULE: the owner's screen and the customer's app see an answer or a new question at once
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
                       AND tablename = 'debt_confirmation') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.debt_confirmation;
  END IF;
END $$;
