# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## 1. Bookings: add the table's own overlap rule (step 2 of the SAFE CONSTRAINT RULE)

Added 2026-11-22. Status: planned for a later update, after every shop runs migration 0056.

**Problem.** Since 0056, create_booking and update_booking refuse overlapping bookings of one place (BOOKING OVERLAP
RULE). The table itself has no rule yet, so a function with a future bug could still save an overlap.

**Why not now.** booking is synced. The cloud is updated first; a shop still on an older version would keep saving
overlapping bookings that a cloud table rule refuses, and each refused row stops that shop's whole sync (RETRY RULE).

**Example.** Riva's hotel PC is offline during the update and saves two overlapping bookings of room 12 the old way; if
the cloud already had the constraint, its next push would fail and nothing else from the hotel would reach the cloud.

**Proposed fix.** A new migration that adds
`EXCLUDE USING gist (id_business WITH =, id_place WITH =, tstzrange(booked_for, departure_at) WITH &&)
WHERE (status IN ('pending', 'arrived') AND departure_at IS NOT NULL AND id_place IS NOT NULL)` (needs the btree_gist
extension). An exclusion constraint cannot be added NOT VALID, so any overlap already saved must be resolved first,
or the migration fails and the shop stops. How to resolve them (for example, cancel the newer of the two and tell
the owner) is the owner's decision when this is built.

**What it changes.** Nothing for users: the functions already refuse the same bookings.

---

## 2. Supplier emails: add the table's own lower-case unique index (step 2 of the SAFE CONSTRAINT RULE)

Added 2026-11-22. Status: planned for a later update, after every shop runs migration 0057.

**Problem.** Since 0057 the functions refuse an active supplier's email that differs from another of the business only
by capital letters (LOOK-ALIKE NAME RULE). The table still has only an exact-match unique index.

**Why not now.** supplier is synced; a shop still on an older version could save "Sales@Noor.com" next to
"sales@noor.com", and a cloud index would refuse that row and stop the shop's sync (RETRY RULE). Look-alike pairs saved
before 0057 would also make the index fail to build.

**Example.** A shop saved Al-Noor twice last year with both spellings; an index added today fails and the update stops.

**Proposed fix.** A new migration that first lists the look-alike pairs already saved and shows them to the owner to
merge (moving one supplier's invoices to the other is a money change, so it cannot be done silently), then adds
`CREATE UNIQUE INDEX ... ON supplier (id_business, lower(email)) WHERE NOT is_deleted`. How to merge old pairs is the
owner's decision when this is built. Staff usernames need no index: they are always saved in lowercase.

**What it changes.** Nothing for users: the functions already refuse the same emails.
