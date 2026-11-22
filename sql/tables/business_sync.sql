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
--   FK ON DELETE CASCADE, as the DESIGN NOTES below say (harmless: a business is never deleted).
--   CHECK switch_requested_to in ('cloud', 'hybrid') or NULL. Why: any other word would leave
--     the switch screen stuck.
--   CHECK counters >= 0.
--   Not synced: each server's copy means something different (SYNC BARRIER).
--   RLS on, no policy: no login reads it directly. Why: the lockdown and the server id are the
--     sync's own state; the apps learn "server offline / switching" from the local server.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| business_sync:   (DEFINED IN sql/tables/business_sync.sql)
--| -id_business                      (bigint. One row per business.
--|                                    Exists on both local and cloud.
--|                                    Auto-created by
--|                                    trg_business_create_sync_state when
--|                                    the Business row is inserted.)
--| -switch_requested_to              (varchar, nullable. 'cloud' while a switch from hybrid to cloud is in progress (see SYNC BARRIER), 'hybrid' while a switch from cloud to hybrid is in progress (see SWITCH FROM CLOUD TO HYBRID). NULL otherwise.)
--| -is_lockdown_mode                 (boolean, NOT NULL, default false.
--|                                    THE lock flag. Read by
--|                                    fn_block_on_lockdown on every local
--|                                    write, and by
--|                                    fn_assert_sync_barrier_clear at the
--|                                    top of money functions. Only the
--|                                    sync/drain process (privileged role)
--|                                    may UPDATE it. See SYNC
--|                                    BARRIER section for the state
--|                                    machine that writes it.)
--| -lockdown_started_at              (timestamp, nullable. When the
--|                                    current lockdown began. NULL when
--|                                    not locked.)
--| -lockdown_pending_at_start        (int, nullable. Queue size at the
--|                                    moment of lock. Diagnostics only —
--|                                    answers "how much was the drain
--|                                    expected to handle?")
--| -lockdown_last_progress_at        (timestamp, nullable. THE auto-unlock
--|                                    signal. Bumped every time pending
--|                                    count DECREASES during a lockdown.
--|                                    "No progress in 5 minutes" is the
--|                                    real timeout condition — "5 minutes
--|                                    elapsed" alone is NOT, because that
--|                                    would unlock a drain that is 4
--|                                    minutes in and about to succeed.)
--| -lockdown_last_progress_count     (int, nullable. Pending count at the
--|                                    last progress moment. Used to detect
--|                                    that a decrease actually happened.)
--| -consecutive_failed_lockdowns     (int, NOT NULL, default 0. THE
--|                                    circuit breaker. Incremented on
--|                                    every timeout auto-unlock. Reset to
--|                                    0 on successful drain (queue empty)
--|                                    or when pending naturally reaches 0
--|                                    while not locked. When >= 2, the
--|                                    barrier does NOT engage again until
--|                                    last_lockdown_failure_at is older
--|                                    than 1 hour — this prevents a
--|                                    genuinely stuck row from causing
--|                                    lock/unlock flapping every 6
--|                                    minutes.)
--| -last_lockdown_failure_at         (timestamp, nullable. When the last
--|                                    timeout auto-unlock happened. Used
--|                                    with consecutive_failed_lockdowns to
--|                                    decide whether the circuit breaker
--|                                    has expired.)
--| -last_lockdown_failure_pending    (int, nullable. Pending count at the
--|                                    last timeout — diagnostics only.)
--| -is_log_download_done            (boolean, NOT NULL, default true. Local
--|                                    only. Set false when a LOCAL START begins and
--|                                    true when the background download of old Log
--|                                    rows has finished (LOCAL START RULE step 5).)
--|   -- Why: while old Log rows are still arriving, Log differs between the cloud and
--|   -- the local server on purpose. The daily comparison and the check before a switch
--|   -- to cloud read this flag so they do not report or refuse because of it.
--| -id_local_server                  (uuid, nullable. The id of the business's ONE active local
--|                                    server (ONE ACTIVE SERVER RULE). Written on the cloud copy
--|                                    when the owner approves a server in pairing; the LOCAL
--|                                    START download copies it to the local server. NULL while
--|                                    no local server was ever paired.)
--|   -- Why: the cloud must know which server may push. A second server pushing rows with the
--|   -- same ids would overwrite the first one's bills on the cloud.
--| -is_replaced                      (boolean, NOT NULL, default false. Local only. Set true when
--|                                    the cloud refuses this server with SERVER_REPLACED; from
--|                                    then on fn_block_on_lockdown rejects every write on it.)
--|   -- Why: a replaced server's writes can never reach the cloud, so it must not keep taking
--|   -- orders and payments that would be lost.
--| -created_at                       (timestamp)
--| -updated_at                       (timestamp)
--|
--| PRIMARY KEY (id_business)
--| FOREIGN KEY (id_business) REFERENCES Business(id) ON DELETE CASCADE
--|
--|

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
