-- business_sync:
-- -id_business
-- -switch_requested_to
-- -is_lockdown_mode
-- -lockdown_started_at
-- -lockdown_pending_at_start
-- -lockdown_last_progress_at
-- -lockdown_last_progress_count
-- -consecutive_failed_lockdowns
-- -last_lockdown_failure_at
-- -last_lockdown_failure_pending
-- -is_log_download_done
-- -id_local_server
-- -is_replaced
-- -created_at
-- -updated_at
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The sync and mode-switch state of one business. Each server keeps its own copy:
--                the local copy holds the lockdown during a switch to cloud (SYNC BARRIER) and
--                whether this server was replaced; the cloud copy holds which local server is
--                the active one (ONE ACTIVE SERVER RULE).
-- USED BY:       fn_block_on_lockdown (every write reads it on the local server), the sync worker
--                and the SYNC BARRIER, pairing, SWITCH FROM CLOUD TO HYBRID, GO BACK TO CLOUD, the
--                LOCAL START RULE (is_log_download_done), the daily checksum.
-- RELATIONSHIPS: business.id → business_sync.id_business   (one-to-one)
-- FIELDS:
--   id_business                   (bigint) the business; one row each, created by
--                                 trg_business_create_sync_state at sign-up
--   switch_requested_to           (varchar(10)) 'cloud' while a switch hybrid → cloud is in
--                                 progress, 'hybrid' while cloud → hybrid is, NULL otherwise
--   is_lockdown_mode              (boolean) THE lock flag of the final drain (SYNC BARRIER
--                                 step 2); while true, every write on the local server is refused
--   lockdown_started_at           (timestamptz) when the current lockdown began
--   lockdown_pending_at_start     (integer) queue size when it began; diagnostics only
--   lockdown_last_progress_at     (timestamptz) last time the pending count went down; "no
--                                 progress for 5 minutes" unlocks (SYNC BARRIER step 5)
--   lockdown_last_progress_count  (integer) the pending count at that moment
--   consecutive_failed_lockdowns  (integer) timeouts in a row; at 2 the barrier waits 1 hour
--   last_lockdown_failure_at      (timestamptz) when the last timeout happened
--   last_lockdown_failure_pending (integer) the pending count at that timeout; diagnostics only
--   is_log_download_done          (boolean) local only meaning: false while old Log rows are
--                                 still downloading after a LOCAL START
--   id_local_server               (uuid) the business's one active local server
--   is_replaced                   (boolean) local only meaning: true once the cloud refused this
--                                 server with SERVER_REPLACED; every write is then refused
--   created_at, updated_at        (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     fn_block_on_lockdown (reads), the pairing, sync worker, SYNC BARRIER and switch
--                functions (write). No staff function writes it.
-- RULES:
--   PRIMARY KEY (id_business): one row per business.
--   FK ON DELETE CASCADE, as the design notes say (harmless: a business is never deleted).
--   CHECK switch_requested_to in ('cloud', 'hybrid') or NULL. Why: any other word would leave
--     the switch screen stuck.
--   CHECK counters >= 0.
--   Not synced: each server's copy means something different (SYNC BARRIER).
--   RLS on, no policy: no login reads it directly. Why: the lockdown and the server id are the
--     sync's own state; the apps learn "server offline / switching" from the local server.

CREATE TABLE public.business_sync (
  id_business                   bigint      NOT NULL,
  switch_requested_to           varchar(10) NULL,
  is_lockdown_mode              boolean     NOT NULL DEFAULT false,
  lockdown_started_at           timestamptz NULL,
  lockdown_pending_at_start     integer     NULL,
  lockdown_last_progress_at     timestamptz NULL,
  lockdown_last_progress_count  integer     NULL,
  consecutive_failed_lockdowns  integer     NOT NULL DEFAULT 0,
  last_lockdown_failure_at      timestamptz NULL,
  last_lockdown_failure_pending integer     NULL,
  is_log_download_done          boolean     NOT NULL DEFAULT true,
  id_local_server               uuid        NULL,
  is_replaced                   boolean     NOT NULL DEFAULT false,
  created_at                    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at                    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_sync_pkey PRIMARY KEY (id_business),
  CONSTRAINT business_sync_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE CASCADE,
  CONSTRAINT business_sync_switch_check CHECK (switch_requested_to IN ('cloud', 'hybrid')),
  CONSTRAINT business_sync_counts_check CHECK (
    consecutive_failed_lockdowns >= 0
    AND (lockdown_pending_at_start IS NULL OR lockdown_pending_at_start >= 0)
    AND (lockdown_last_progress_count IS NULL OR lockdown_last_progress_count >= 0)
    AND (last_lockdown_failure_pending IS NULL OR last_lockdown_failure_pending >= 0))
);
