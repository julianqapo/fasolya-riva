-- passkey_signup:
-- -id
-- -ip
-- -made_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row per customer account made with Face ID or a fingerprint (a passkey) and no email: the address it
--                came from and when (PASSKEY SIGN-UP RULE). note_passkey_signup counts this address's last hour and
--                refuses the 31st, so a script cannot make thousands of empty accounts (each one an active account
--                Supabase bills for). An email sign-up is not counted here: Supabase limits the codes it sends.
-- USED BY:       rpc/note_passkey_signup.sql, called by the customer-signup cloud function before it makes the account.
-- RELATIONSHIPS: none. A row is saved before the account exists, and it is only a counter.
-- FIELDS:
--   id       (bigint) row number
--   ip       (inet) the address of the phone that asked, as the cloud's proxy saw it (never a header the phone chose)
--   made_at  (timestamptz) when the account was asked for
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/note_passkey_signup.sql (counts this address's last hour, adds a row, deletes rows older than 24 hours)
-- RULES:
--   No id_business (on the NO ID_BUSINESS list of the BUSINESS ISOLATION RULE). Why: a customer account belongs to no
--     business, and the row is saved before anyone is logged in.
--   Cloud only: customers only talk to the cloud.
--   May be hard-deleted (SOFT-DELETE RULE): rows older than 24 hours, by note_passkey_signup itself. Why safe: they are
--     only a counter, and an IP address is personal data, so it is kept no longer than the limit needs.
--   30 an hour per address. Why so many: a restaurant's Wi-Fi, and a mobile network that puts many phones behind one
--     address, give every guest the same address. Example: 20 new guests at Riva on a Friday all sign up on her Wi-Fi.
--   INDEX (ip, made_at): the count reads only this address's last hour.
--   INDEX (made_at): the cleanup.
--   RLS on, no policy, no grant: no login reads or writes it.

CREATE TABLE public.passkey_signup (
  id       bigserial   NOT NULL,
  ip       inet        NOT NULL,
  made_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT passkey_signup_pkey PRIMARY KEY (id)
);

CREATE INDEX passkey_signup_ip_idx ON public.passkey_signup (ip, made_at);
CREATE INDEX passkey_signup_made_at_idx ON public.passkey_signup (made_at);
