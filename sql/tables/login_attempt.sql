-- login_attempt:
-- -id
-- -ip
-- -organization_slug
-- -username
-- -failed_at
-- -succeeded
-- -device
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       One row per WRONG staff or owner POS login on this server: the address it came from, the link
--                name and username that were typed, and when (LOGIN TRY LIMIT RULE). check_staff_password counts
--                these rows to block an address that keeps guessing, without blocking the real person on another
--                device. The typed password is never stored, right or wrong.
-- USED BY:       rpc/check_staff_password.sql (counts, adds, clears), rpc/cleanup_login_attempts.sql (the nightly
--                cleanup, through run_daily_jobs).
-- RELATIONSHIPS: none. The typed link name and username are kept as text, not as links to business and staff:
--                a wrong try may name a business or a username that does not exist.
-- FIELDS:
--   id                 (bigint) row number on this server
--   ip                 (inet) the address of the device that tried, as the login server saw it (cloud: the
--                      person's internet address; local server: the tablet's address on the shop's network)
--   organization_slug  (varchar(40)) the link name that was typed, lowercased (at most 40 characters kept)
--   username           (varchar(50)) the username that was typed, lowercased (at most 50 characters kept)
--   failed_at          (timestamptz) when the try happened
--   succeeded          (boolean, default false, 0397) true = a RIGHT login on the shop's network: this person uses this tablet,
--                      so it is never slowed down when somebody guesses their username (LOGIN TRY LIMIT RULE point 7). One row per address +
--                      username, the last one. Never written on the cloud, which keeps no address of a right login.
--   device             (text, nullable, 0400) only on a right login (succeeded): the fingerprint (SHA-256, 64 hex characters)
--                      of the random name the tablet's browser made for itself and sends with each login (p_device), never
--                      the name. The tablet is then known at any address. Why: the router changes addresses. Example: after
--                      a power cut every tablet got a new one, none was known, and a person whose username was being
--                      guessed could not log in anywhere. One row per tablet + username, the last one. Empty when the
--                      browser sent no name (it could keep none).
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/check_staff_password.sql (reads, inserts a wrong try, deletes the pair's rows after a correct
--                login), rpc/cleanup_login_attempts.sql (deletes wrong tries older than 24 hours, right logins
--                older than 7 days)
-- RULES:
--   No id_business (on the NO ID_BUSINESS list of the BUSINESS ISOLATION RULE). Why: a row is saved before anyone
--     is logged in, often for a link name that belongs to no business, and the address limit counts tries
--     against every business together. Nothing in it is a business's data.
--   Not synced: each server limits the logins it checks itself.
--   May be hard-deleted (SOFT-DELETE RULE): wrong tries older than 24 hours and right logins older than 7 days (the
--     nightly cleanup), and the rows of one
--     address + link name + username after a correct login from there. Why safe: they are only a counter; an
--     IP address is personal data, so it is kept no longer than a block needs.
--   INDEX (ip, failed_at): the two counts of every login read only this address's last 15 minutes.
--   INDEX (failed_at): the nightly cleanup.
--   INDEX (organization_slug, username, failed_at): a username's wrong tries from every address (point 7, 0397).
--   CHECK device only on a right login, and only a fingerprint (login_attempt_device_check, 0400). Why: a tablet's name
--     itself could be shown again by whoever reads the table; its fingerprint cannot.
--   RLS on, no policy, no grant: no login reads or writes it.

CREATE TABLE public.login_attempt (
  id                bigserial   NOT NULL,
  ip                inet        NOT NULL,
  organization_slug varchar(40) NOT NULL,
  username          varchar(50) NOT NULL,
  failed_at         timestamptz NOT NULL DEFAULT pg_catalog.now(),
  succeeded         boolean     NOT NULL DEFAULT false,   -- added by 0397 (LOGIN TRY LIMIT RULE point 7)
  device            text        NULL,                     -- added by 0400: the tablet's own name, as its fingerprint
  CONSTRAINT login_attempt_pkey PRIMARY KEY (id),
  CONSTRAINT login_attempt_device_check CHECK (device IS NULL OR (succeeded AND device ~ '^[0-9a-f]{64}$'))
);

CREATE INDEX login_attempt_ip_idx ON public.login_attempt (ip, failed_at);
CREATE INDEX login_attempt_failed_at_idx ON public.login_attempt (failed_at);
CREATE INDEX login_attempt_name_idx ON public.login_attempt (organization_slug, username, failed_at);
