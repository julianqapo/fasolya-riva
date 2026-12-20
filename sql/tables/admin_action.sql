-- admin_action:
-- -id
-- -id_admin_user
-- -id_business
-- -action
-- -reason
-- -details
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Everything an admin did in the admin app: who, to which business, what, and why. Rows are only added.
--                Why: a month added by hand writes the same business_subscription row a real payment writes; this is the
--                only place that says it was an admin, and why. Example: Riva pays 15 USD in cash on 20 December; the
--                admin adds her month with "paid 15 USD cash, receipt 41"; a year later the row still says who and why.
-- USED BY:       every admin function that changes something adds one row, in the same transaction: admin_add_admin,
--                admin_disable_admin, admin_add_alert_email, admin_remove_alert_email (0379); admin_add_month, admin_reverse_month (0380).
-- RELATIONSHIPS: admin_user.id → admin_action.id_admin_user (one-to-many)
--                business.id → admin_action.id_business (one-to-many; NULL for an action on no business)
-- FIELDS:
--   id             (bigint) row number
--   id_admin_user  (bigint) the admin who did it
--   id_business    (bigint, NULL for an action on no business: an admin or an alert email added or removed) the business
--   action         (varchar(40)) add_month | reverse_month (a business's paid time) | add_admin | disable_admin |
--                  delete_admin (0391) | add_alert_email | remove_alert_email
--   reason         (text) why, typed by the admin: 3 to 500 characters
--   details        (jsonb object, at most 4,000 characters) what was changed, e.g. {"id_business_subscription": 88}
--   created_at     (timestamptz)
-- TRIGGERS:      trg_admin_action_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql (APPEND_ONLY)
-- FUNCTIONS:     rpc/admin_add_admin.sql, rpc/admin_disable_admin.sql, rpc/admin_delete_admin.sql, rpc/admin_add_alert_email.sql,
--                rpc/admin_remove_alert_email.sql, rpc/admin_add_month.sql, rpc/admin_reverse_month.sql (insert);
--                rpc/admin_business_detail.sql, rpc/admin_list_actions.sql (read, 0384)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): cloud only, no login has any right on it.
--   id_business is NULL only for the actions on no business, and set for the two on a business's paid time (CHECK). Why:
--     a month added "to nobody" could never be traced to the business that got it.
--   CHECK reason 3 to 500 characters once trimmed. Why: an empty reason is the record nobody can explain later.
--   CHECK details a JSON object of at most 4,000 characters.
--   Append-only: UPDATE and DELETE raise APPEND_ONLY (trg_admin_action_immutable). Why: a record an admin could edit
--     proves nothing.

CREATE TABLE public.admin_action (
  id             bigserial   NOT NULL,
  id_admin_user  bigint      NOT NULL,
  id_business    bigint      NULL,
  action         varchar(40) NOT NULL,
  reason         text        NOT NULL,
  details        jsonb       NOT NULL DEFAULT '{}'::jsonb,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT admin_action_pkey PRIMARY KEY (id),
  CONSTRAINT admin_action_admin_fkey FOREIGN KEY (id_admin_user) REFERENCES public.admin_user (id) ON DELETE RESTRICT,
  CONSTRAINT admin_action_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT admin_action_action_check CHECK (action IN ('add_month', 'reverse_month', 'add_admin', 'disable_admin',
    'delete_admin', 'add_alert_email', 'remove_alert_email')) NOT VALID,
  CONSTRAINT admin_action_business_check CHECK ((id_business IS NOT NULL) = (action IN ('add_month', 'reverse_month'))),
  CONSTRAINT admin_action_reason_check CHECK (pg_catalog.char_length(pg_catalog.btrim(reason)) BETWEEN 3 AND 500),
  CONSTRAINT admin_action_details_check CHECK (pg_catalog.jsonb_typeof(details) = 'object'
    AND pg_catalog.char_length(details::text) <= 4000)
);
ALTER TABLE public.admin_action ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
CREATE TRIGGER trg_admin_action_immutable BEFORE UPDATE OR DELETE ON public.admin_action
  FOR EACH ROW EXECUTE FUNCTION public.fn_raise_immutable();
