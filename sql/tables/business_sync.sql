-- business_sync:
-- -id_business
-- -switch_requested_to
-- -is_lockdown_mode
-- -lockdown_started_at
-- -lockdown_pending_at_start
-- -lockdown_last_progress_at
-- -lockdown_last_progress_count
-- -lockdown_repaired_at
-- -consecutive_failed_lockdowns
-- -last_lockdown_failure_at
-- -last_lockdown_failure_pending
-- -is_log_download_done
-- -log_download_until
-- -id_local_server
-- -is_replaced
-- -server_approved_at
-- -switch_requested_at
-- -last_applied_queue_id
-- -last_cleaned_queue_id
-- -last_synced_at
-- -copy_rows
-- -copy_total
-- -copy_reported_at
-- -unsent_count
-- -unsent_reported_at
-- -photos_fetched
-- -photos_to_fetch
-- -photos_sent
-- -photos_to_send
-- -photos_reported_at
-- -last_compared_day
-- -pos_reset_hash
-- -pos_reset_at
-- -pending_local_server
-- -pending_requested_by
-- -pending_requested_at
-- -server_version
-- -server_version_at
-- -dns_calls
-- -dns_calls_since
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
--                LOCAL START RULE (is_log_download_done, log_download_until), the daily checksum, apply_sync_batch and
--                get_sync_position (last_applied_queue_id), cleanup_sync_queue and requeue_after_cloud_restore
--                (last_cleaned_queue_id): SYNC POSITION RULE.
-- RELATIONSHIPS: business.id → business_sync.id_business   (one-to-one)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   -id_business                      (bigint. One row per business.
--                                      Exists on both local and cloud.
--                                      Auto-created by
--                                      trg_business_create_sync_state when
--                                      the Business row is inserted.)
--   -switch_requested_to              (varchar, nullable. 'cloud' while a switch from hybrid to cloud is in progress (see SYNC BARRIER), 'hybrid' while a switch from cloud to hybrid is in progress (see SWITCH FROM CLOUD TO HYBRID). NULL otherwise.)
--   -is_lockdown_mode                 (boolean, NOT NULL, default false.
--                                      THE lock flag. Read by
--                                      fn_block_on_lockdown on every local
--                                      write, and by
--                                      fn_assert_sync_barrier_clear at the
--                                      top of money functions. Only the
--                                      sync/drain process (privileged role)
--                                      may UPDATE it. See SYNC
--                                      BARRIER section for the state
--                                      machine that writes it.)
--   -lockdown_started_at              (timestamp, nullable. When the
--                                      current lockdown began. NULL when
--                                      not locked.)
--   -lockdown_pending_at_start        (int, nullable. Queue size at the
--                                      moment of lock. Diagnostics only —
--                                      answers "how much was the drain
--                                      expected to handle?")
--   -lockdown_last_progress_at        (timestamp, nullable. THE auto-unlock
--                                      signal. Bumped every time pending
--                                      count DECREASES during a lockdown.
--                                      "No progress in 5 minutes" is the
--                                      real timeout condition — "5 minutes
--                                      elapsed" alone is NOT, because that
--                                      would unlock a drain that is 4
--                                      minutes in and about to succeed.)
--   -lockdown_last_progress_count     (int, nullable. Pending count at the
--                                      last progress moment. Used to detect
--                                      that a decrease actually happened.)
--   -lockdown_repaired_at             (timestamp, nullable. Local copy, 0333: when the move's repair (SYNC BARRIER step 4b,
--                                      sync_barrier_requeue's last table) was queued. It counts only for the lock it was
--                                      made under (at or after lockdown_started_at), and every unlock clears it, so it can
--                                      never refuse a later move without its own repair. Why in the database: the worker
--                                      kept it in memory, so a restart repaired the same tables twice, the restaurant locked
--                                      meanwhile. NULL on the cloud copy. Not written since 2026-12-19 (owner: no repair,
--                                      SYNC BARRIER step 4); every unlock still clears it.)
--   -consecutive_failed_lockdowns     (int, NOT NULL, default 0. THE
--                                      circuit breaker. Incremented on
--                                      every timeout auto-unlock. Reset to
--                                      0 on successful drain (queue empty)
--                                      or when pending naturally reaches 0
--                                      while not locked. When >= 2, the
--                                      barrier does NOT engage again until
--                                      last_lockdown_failure_at is older
--                                      than 1 hour — this prevents a
--                                      genuinely stuck row from causing
--                                      lock/unlock flapping every 6
--                                      minutes.)
--   -last_lockdown_failure_at         (timestamp, nullable. When the last
--                                      timeout auto-unlock happened. Used
--                                      with consecutive_failed_lockdowns to
--                                      decide whether the circuit breaker
--                                      has expired.)
--   -last_lockdown_failure_pending    (int, nullable. Pending count at the
--                                      last timeout — diagnostics only.)
--   -is_log_download_done            (boolean, NOT NULL, default true. Local
--                                      only. Set false when a LOCAL START begins and
--                                      true when the background download of old Log
--                                      rows has finished (LOCAL START RULE step 5).)
--     Why: while old Log rows are still arriving, Log differs between the cloud and
--     the local server on purpose. The daily comparison and the check before a switch
--     to cloud read this flag so they do not report or refuse because of it.
--   -log_download_until              (bigint, nullable. Local only, 0410. The highest
--                                      cloud log.id at the moment this PC started its
--                                      first copy; cleared to NULL once
--                                      is_log_download_done becomes true. Always NULL
--                                      on the cloud copy.)
--     Why: after the PC starts, it writes new local log rows with ids above this cutoff
--     and syncs them up to the cloud while old log history is still downloading in the
--     background. Saving this cutoff tells the background download where old history ends,
--     so it never mistakes a newly synced local log row for old history and skips copying
--     the missing older rows.
--   -id_local_server                  (uuid, nullable. The id of the business's ONE active local
--                                      server (ONE ACTIVE SERVER RULE): the fingerprint of that PC's
--                                      secret, never the secret (SHOP PC SECRET RULE). Written on the cloud copy
--                                      when the owner approves the waiting PC in pairing; the LOCAL
--                                      START download copies it to the local server. NULL while
--                                      no local server was ever paired.)
--     Why: the cloud must know which server may push. A second server pushing rows with the
--     same ids would overwrite the first one's bills on the cloud.
--   -pending_local_server             (uuid, nullable. Cloud copy: a new PC waiting for the owner's approval
--                                      (SERVER APPROVAL RULE), as its secret's fingerprint. Any staff member logged in on the new PC asks
--                                      (request_local_server); only the owner approves it (approve_local_server)
--                                      or rejects it (reject_local_server). One at a time: a new request
--                                      replaces the waiting one. NULL when nothing waits; always NULL locally.)
--     Why: connecting a new PC switches the current one off for good. Example: Ali installs the app at home and
--     connects his laptop; it only waits, Riva's restaurant PC keeps working, and she rejects it.
--   -pending_requested_by             (bigint, nullable. The staff member who asked; (id_business,
--                                      pending_requested_by) → staff. Set with pending_local_server.)
--   -pending_requested_at             (timestamp, nullable. When they asked. Set with pending_local_server.)
--   -is_replaced                      (boolean, NOT NULL, default false. Local only. Set true when
--                                      the cloud refuses this server with SERVER_REPLACED; from
--                                      then on fn_block_on_lockdown rejects every write on it.)
--     Why: a replaced server's writes can never reach the cloud, so it must not keep taking
--     orders and payments that would be lost.
--   -server_approved_at               (timestamp, nullable. Cloud copy: when the owner last approved a
--                                      local server (approve_local_server). NULL on the local copy.)
--   -switch_requested_at              (timestamp, nullable. Cloud copy: when the owner last asked for a
--                                      mode switch (request_mode_switch). NULL on the local copy.)
--     Why both (0047): these owner actions must leave a record. In cloud mode they also write a Log
--     row; a hybrid business's Log on the cloud is read-only (SYNC LOCK GUARD), so these two fields
--     are the record there. Example: someone with the owner's phone pairs their own laptop at 02:00;
--     the shop PC is switched off and the morning's question "what happened?" has an answer.
--   -last_applied_queue_id            (bigint, nullable. Cloud copy: the highest sync_queue id of the active server that
--                                      the cloud has applied. Raised by apply_sync_batch in the same transaction as the
--                                      rows, never lowered by it; set to NULL (nothing applied yet) by approve_local_server
--                                      and by the freeze step of SWITCH FROM CLOUD TO HYBRID, because a new server or a
--                                      fresh local database numbers its queue from 1 again. Read by get_sync_position.
--                                      Not used on the local copy.)
--     Why (SYNC POSITION RULE): it is saved with the data, so when the cloud is restored to an earlier time it goes
--     back with the data and tells the local server exactly which of its sent changes the cloud lost. Example: the
--     cloud is restored to 18:00; it says 3,200 while Riva's PC has sent up to 5,000, so the PC sends 3,201-5,000 again.
--   -last_cleaned_queue_id            (bigint, nullable. Local copy: the highest sync_queue id that cleanup_sync_queue
--                                      has deleted. NULL while nothing was deleted. Not used on the cloud copy.)
--     Why: completed rows are kept 30 days. If the cloud lost rows that were already deleted here, they cannot be sent
--     again; requeue_after_cloud_restore refuses (SYNC_RESTORE_TOO_OLD) instead of sending later rows over a gap.
--   -last_synced_at                   (timestamp, nullable. Cloud copy: when apply_sync_batch last saved rows the shop PC
--                                      sent. NULL until the first. Not used on the local copy.)
--   -copy_rows, -copy_total           (bigint, nullable. Cloud copy: how far the shop PC's first copy of the business is,
--   -copy_reported_at                  rows written of rows to copy, and when it last said so (report_local_server,
--                                      LOCAL START RULE); during the move back to the cloud (switch_requested_to 'cloud'),
--                                      the changes sent of those to send (SYNC BARRIER, 0171). All three set together or
--                                      all NULL. Not used on the local copy.)
--   -unsent_count                     (integer, nullable. Cloud copy: how many of its changes the shop PC still had to
--   -unsent_reported_at                send when it last said so, and when (report_local_server, from its sync worker
--                                      about every 30 seconds while it reaches the cloud). Both set together or both NULL.
--                                      Not used on the local copy.)
--     Why these six (0163): the owner's Shop PC card on the cloud showed only "Switching…" and then "The shop PC", so
--     the owner could not see how far the copy was, nor whether the shop's changes still reached the cloud. Example: the
--     shop's internet has been down since yesterday; the card now says in red that the shop PC has not reached the
--     cloud since 21:10, so the owner knows the cloud copy is old and nothing since then is backed up
--     (get_local_server_status: sync_problem).
--   -photos_fetched, -photos_to_fetch (integer, nullable. Cloud copy: the product photos the shop PC moves after the tables
--   -photos_sent, -photos_to_send      (IMAGE SYNC RULE): photos fetched from the cloud of those to fetch (a new PC), and
--   -photos_reported_at                sent to the cloud of those to send, and when it last said so (report_local_server,
--                                      every few seconds while they move, once more when done). All five set together or
--                                      all NULL. Not used on the local copy.)
--     Why (0182, owner 2026-12-01): the business works as soon as its tables are copied, and the photos follow; the owner
--     sees them as their own bar with the time left. Example: Riva switches to her shop PC with 300 dish photos; orders
--     start once the tables are in, and the card shows "Photos: 120 of 300, about 1 min left".
--   -last_compared_day                (date, nullable. Local copy: the business's own day (fn_business_today) of the last
--                                      daily comparison with the cloud (SYNC HEALTH RULE, finish_sync_comparison). NULL until
--                                      the first. Not used on the cloud copy.)
--     Why (0167): the comparison runs once a day, after the business's midnight; kept in the database, a restart of the
--     shop PC never compares twice in one day nor skips a day. Not written since 2026-12-19 (owner: no daily comparison,
--     SYNC HEALTH RULE).
--   -pos_reset_hash                   (text, nullable. Cloud copy: the owner's new shop PC password, already hashed (bcrypt),
--                                      waiting for the shop PC (OWNER PASSWORD FROM THE CLOUD RULE, 0173); NULL when none
--                                      waits. Never on the local copy. Never readable by a login: only the business's active
--                                      shop PC receives it (get_sync_position), as it already holds every staff hash
--                                      (PASSWORD HASH RULE).)
--   -pos_reset_at                     (timestamptz, nullable. Cloud copy: when the owner asked (request_owner_pos_password);
--                                      set with the hash. Local copy: the request this PC last applied
--                                      (apply_owner_pos_password), so the same request is never applied twice.)
--     Why (0173): in hybrid the shop PC accepts only the username and password, and the cloud copy is read only; an owner
--     who forgot that password could not get in anywhere. Example: Riva forgets it at home on Friday night; she sets a new
--     one on the cloud with her email code, and her shop PC takes it within 30 seconds.
--   -server_version                   (varchar(20), nullable. Cloud copy: the version of our program the active shop PC
--   -server_version_at                 runs, as x.y.z, and when it last said so (report_server_version, at every start of
--                                      its error log worker, in both modes, 0377). Both set or both NULL. NULL until the PC
--                                      reports, and on a PC run while developing (no version). Not used on the local copy.)
--     Why (0376, owner 2026-12-20): the admin app shows which shops run which version, so a shop that never taps "Update
--     now", or is still on a withdrawn version, is seen. Example: release 1.9 fixes a security hole; the admin sees three
--     shops still on 1.8 and calls them.
--   -dns_calls                        (integer, NOT NULL, default 0. Cloud copy: how many times the active shop PC asked
--   -dns_calls_since                   for its DNS records (server_dns_name) in the hour that began at dns_calls_since
--                                      (timestamptz, nullable: NULL until the first call). At most 60 (DNS CALL LIMIT RULE,
--                                      0398, 0399). Not used on the local copy.)
--     Why: every shop's records are written with one DNS key, which the provider limits (1,200 requests in 5 minutes).
--     Example: one PC asking in a loop used it up, and Riva's PC, whose address changed after a power cut, could not
--     point its name to the new address, so no tablet found it.
--   -created_at                       (timestamp)
--   -updated_at                       (timestamp)
-- TRIGGERS:      trg_business_sync_server_guard  BEFORE UPDATE OF id_local_server → triggers/fn_business_sync_server_guard.sql
--                (cloud copy: the active server changes only to the PC that was waiting, or to none, SERVER APPROVAL RULE)
-- FUNCTIONS:     fn_block_on_lockdown (reads), the pairing, sync worker, SYNC BARRIER and switch
--                functions (write); request_local_server, reject_local_server (the waiting PC);
--                disconnect_local_server (clears id_local_server and its status in cloud mode, 0409);
--                apply_sync_batch, approve_local_server, switch_step, cleanup_sync_queue
--                (write the queue ids; apply_sync_batch also last_synced_at); report_local_server (the copy,
--                unsent and photo fields); report_server_version (the version fields, 0377); server_dns_name (the dns_calls fields, 0399); get_local_server_status (reads them for the owner's card); get_sync_position, requeue_after_cloud_restore (read them); start_sync_comparison
--                (reads last_compared_day), finish_sync_comparison (writes it), neither called since 2026-12-19; sync_barrier_lock, sync_barrier_progress,
--                sync_barrier_end (local: the lockdown fields, SYNC BARRIER); request_owner_pos_password and
--                confirm_owner_pos_password (cloud: the pos_reset fields), get_sync_position and get_local_server_status
--                (cloud: read them), apply_owner_pos_password (local: pos_reset_at). No staff
--                function writes it.
-- RULES:
--   CHECK switch_requested_to in ('cloud', 'hybrid') or NULL. Why: any other word would leave
--     the switch screen stuck.
--   CHECK counters >= 0, and both queue ids >= 0 (0070, NOT VALID: SAFE CONSTRAINT RULE).
--   CHECK the three pending_ fields are all set or all NULL, and a waiting PC is never the active one (0094, NOT
--   VALID: SAFE CONSTRAINT RULE; every older row has them NULL). FOREIGN KEY (id_business, pending_requested_by) →
--   staff (0094, NOT VALID). Why: a half-saved request ("waiting, asked by nobody") or approving the PC that is already
--   active would leave the owner's screen showing a request that cannot be answered.
--   CHECK the copy fields all set or all NULL, rows copied between 0 and the rows to copy; the unsent fields both set
--   or both NULL, the count 0 or more (0163, NOT VALID: SAFE CONSTRAINT RULE; every older row has them NULL). Why: a
--   card reading "4,000 of 3,000 records" or "-2 waiting" would tell the owner nothing true.
--   CHECK the photo fields all set or all NULL, photos done between 0 and the photos to do (0182, NOT VALID: SAFE
--     CONSTRAINT RULE; every older row has them NULL). Why: "Photos: 310 of 300" would tell the owner nothing true.
--   CHECK the version fields both set or both NULL, the version x.y.z (0376, NOT VALID: SAFE CONSTRAINT RULE; every older
--     row has them NULL). Why: "version banana" would tell the admin nothing about which fixes the shop has.
--   CHECK log_download_until is NULL or >= 0 (0410, NOT VALID: SAFE CONSTRAINT RULE; every older row has it NULL).
--     Why: a negative log id can never exist, and 0 means the cloud had no old log rows when the copy began.
--   CHECK a waiting shop PC password is a bcrypt hash with the time it was asked (0173, NOT VALID: SAFE CONSTRAINT RULE).
--     Why: anything else saved there would become the owner's password on the shop PC and lock them out.
--   Not synced: each server's copy means something different (SYNC BARRIER).
--   RLS: on the cloud, only the business's active shop PC reads its own row, and only id_business and switch_requested_to
--     (a two-column grant; 0204), sent live (REALTIME RULE) so it hears at once that the owner asked to switch to it. No other
--     login reads the table, and on the local server none does. Why only two: pos_reset_hash is the owner's password. A
--     column added later stays unreadable.
--     Why no other login: the lockdown and the server id are the sync's own state; the apps learn "server offline /
--     switching" from the local server.
--   The FK's ON DELETE CASCADE is harmless: a business is never deleted.
--   UNIQUE INDEX (id_local_server) (0212). Why: the cloud finds a shop PC's business by the PC alone (check_local_server).
--   PRIMARY KEY (id_business)
--   FOREIGN KEY (id_business) REFERENCES Business(id) ON DELETE CASCADE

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
  log_download_until            bigint      NULL,   -- added by 0410: highest cloud log.id when the first copy started; stops background log download from skipping old rows when new local logs sync up
  id_local_server               uuid        NULL,
  is_replaced                   boolean     NOT NULL DEFAULT false,
  server_approved_at            timestamptz NULL,
  pending_local_server          uuid        NULL,
  pending_requested_by          bigint      NULL,
  pending_requested_at          timestamptz NULL,
  switch_requested_at           timestamptz NULL,
  last_applied_queue_id         bigint      NULL,
  last_cleaned_queue_id         bigint      NULL,
  last_synced_at                timestamptz NULL,
  copy_rows                     bigint      NULL,
  copy_total                    bigint      NULL,
  copy_reported_at              timestamptz NULL,
  unsent_count                  integer     NULL,
  unsent_reported_at            timestamptz NULL,
  photos_fetched                integer     NULL,
  photos_to_fetch               integer     NULL,
  photos_sent                   integer     NULL,
  photos_to_send                integer     NULL,
  photos_reported_at            timestamptz NULL,
  last_compared_day             date        NULL,
  pos_reset_hash                text        NULL,
  pos_reset_at                  timestamptz NULL,
  server_version                varchar(20) NULL,
  server_version_at             timestamptz NULL,
  dns_calls                     integer     NOT NULL DEFAULT 0,   -- added by 0398 (DNS CALL LIMIT RULE)
  dns_calls_since               timestamptz NULL,
  lockdown_repaired_at          timestamptz NULL,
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
    AND (last_lockdown_failure_pending IS NULL OR last_lockdown_failure_pending >= 0)),
  -- SYNC POSITION RULE (0070): a queue id is never negative
  CONSTRAINT business_sync_queue_ids_check CHECK (
    (last_applied_queue_id IS NULL OR last_applied_queue_id >= 0)
    AND (last_cleaned_queue_id IS NULL OR last_cleaned_queue_id >= 0)),
  -- SERVER APPROVAL RULE (0094): one waiting PC, fully recorded, never the active one
  CONSTRAINT business_sync_pending_check CHECK (
    (pending_local_server IS NULL) = (pending_requested_by IS NULL)
    AND (pending_local_server IS NULL) = (pending_requested_at IS NULL)
    AND (pending_local_server IS NULL OR pending_local_server IS DISTINCT FROM id_local_server)),
  -- OWNER PASSWORD FROM THE CLOUD RULE (0173): a waiting password is a bcrypt hash and says when it was asked
  CONSTRAINT business_sync_pos_reset_check CHECK (
    pos_reset_hash IS NULL OR (pos_reset_at IS NOT NULL AND pos_reset_hash ~ '^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$')),
  CONSTRAINT business_sync_pending_staff_fkey FOREIGN KEY (id_business, pending_requested_by)
    REFERENCES public.staff (id_business, id),
  -- the shop PC's reports (0163): whole, and never a count that cannot be
  CONSTRAINT business_sync_report_check CHECK (
    (copy_rows IS NULL) = (copy_total IS NULL) AND (copy_rows IS NULL) = (copy_reported_at IS NULL)
    AND (copy_rows IS NULL OR (copy_rows >= 0 AND copy_rows <= copy_total))
    AND (unsent_count IS NULL) = (unsent_reported_at IS NULL) AND (unsent_count IS NULL OR unsent_count >= 0)),
  -- the photos (0182): all five or none, each count whole and never more than its total
  CONSTRAINT business_sync_photo_report_check CHECK (
    (photos_reported_at IS NULL) = (photos_fetched IS NULL) AND (photos_reported_at IS NULL) = (photos_to_fetch IS NULL)
    AND (photos_reported_at IS NULL) = (photos_sent IS NULL) AND (photos_reported_at IS NULL) = (photos_to_send IS NULL)
    AND (photos_reported_at IS NULL OR (photos_fetched BETWEEN 0 AND photos_to_fetch AND photos_sent BETWEEN 0 AND photos_to_send))),
  CONSTRAINT business_sync_version_check CHECK ((server_version IS NULL) = (server_version_at IS NULL)
    AND (server_version IS NULL OR server_version ~ '^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$')),
  -- DNS CALL LIMIT RULE (0398): never more than 60 counted, and a count only with the hour it belongs to
  CONSTRAINT business_sync_dns_calls_check CHECK (dns_calls BETWEEN 0 AND 60 AND (dns_calls = 0 OR dns_calls_since IS NOT NULL)),
  -- LOCAL START RULE (0410): a saved log download cutoff is never negative
  CONSTRAINT business_sync_log_download_until_check CHECK (log_download_until IS NULL OR log_download_until >= 0)
);
-- one shop PC is the active server of at most one business (0212)
CREATE UNIQUE INDEX business_sync_id_local_server_key ON public.business_sync (id_local_server);
COMMENT ON COLUMN public.business_sync.log_download_until IS
  'Local only: the highest cloud log.id when this shop PC started its first copy. Background log download copies old cloud logs up to this id so newly synced local logs never make it skip missing history; cleared to NULL when is_log_download_done becomes true.';
