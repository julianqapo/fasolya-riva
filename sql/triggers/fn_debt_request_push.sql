-- fn_debt_request_push() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  PUSH RULE (0235): a new debt request queues "confirm or deny a debt of …" for the customer who was asked
--           (push_outbox, sent by push_batch and the push sender). Why: the bill stays open until they answer, so they
--           must know at once, also with the app closed.
-- KIND:     COMPUTE
-- ATTACHED: trg_debt_request_push AFTER INSERT ON debt_request FOR EACH ROW
-- TABLES:   join_table (read), push_outbox (insert)
-- LOCKS:    none
-- ERRORS:   none.

CREATE FUNCTION public.fn_debt_request_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
  SELECT NEW.id_business, 'debt_request', NEW.id::text, 'customer', j.id_customer
    FROM public.join_table j WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table
  ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_debt_request_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_push() FROM PUBLIC;

CREATE TRIGGER trg_debt_request_push AFTER INSERT ON public.debt_request
  FOR EACH ROW EXECUTE FUNCTION public.fn_debt_request_push();
