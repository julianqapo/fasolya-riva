-- fn_debt_confirmation_push() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  PUSH RULE: a new debt question tells the customer "confirm or deny" (audience 'customer'; not when it is
--           recorded already confirmed, from a debt request they confirmed: 0235); a customer's
--           denial tells the owner and the staff who handle debts (take_payment, manage_customers, corrections: DEBT
--           CONFIRMATION RULE point 5; audience 'staff'). The question is made by a cloud trigger that also runs for
--           synced debts, so this runs for them too, and writes only its own cloud-only table.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_debt_confirmation_push_ask AFTER INSERT ON debt_confirmation FOR EACH ROW;
--           trg_debt_confirmation_push_denied AFTER UPDATE OF status ON debt_confirmation FOR EACH ROW WHEN it turns denied
-- TABLES:   push_outbox (insert)
-- LOCKS:    none (UNIQUE (id_business, event, ref, audience): each question and each denial queues once)
-- ERRORS:   none

CREATE FUNCTION public.fn_debt_confirmation_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status <> 'pending' THEN
    NULL;   -- a debt the customer confirmed before it was made (0235): nothing to ask
  ELSIF TG_OP = 'INSERT' THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
    VALUES (NEW.id_business, 'debt_question', NEW.id::text, 'customer', NEW.id_customer) ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  ELSE
    INSERT INTO public.push_outbox (id_business, event, ref, audience)
    VALUES (NEW.id_business, 'debt_denied', NEW.id::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_debt_confirmation_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_confirmation_push() FROM PUBLIC;
CREATE TRIGGER trg_debt_confirmation_push_ask AFTER INSERT ON public.debt_confirmation
  FOR EACH ROW EXECUTE FUNCTION public.fn_debt_confirmation_push();
CREATE TRIGGER trg_debt_confirmation_push_denied AFTER UPDATE OF status ON public.debt_confirmation
  FOR EACH ROW WHEN (NEW.status = 'denied' AND OLD.status = 'pending')
  EXECUTE FUNCTION public.fn_debt_confirmation_push();
