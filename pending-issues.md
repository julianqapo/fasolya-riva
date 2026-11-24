# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## 1. The place table's own "no two places with the same number" rule (PLACE NUMBER RULE, step 2)

What goes wrong without it: create_place and update_place refuse a second "table 5" since 0076, but the table itself does
not, so a bug in a future function, or a wrong sync push, could still save one. Example: two "table 5"s; the kitchen ticket
for table 5 goes to the wrong table.
Why not yet: place is synced. The SAFE CONSTRAINT RULE adds a table rule on a synced table one update AFTER the functions
refuse the bad value, so a shop still on the old version can never save a row the cloud then refuses (its sync would stop).
The fix, in the next update after 0076: a migration (RUNS ON: both) that first renames any duplicate still in use (keeps
the oldest; the others get the label "dup" + their id, so nothing is lost and the owner can fix them), then
CREATE UNIQUE INDEX place_number_key ON public.place (id_business, number, pg_catalog.lower(COALESCE(characters, '')))
WHERE NOT is_deleted; plus a DATABASE IS THE GATE test that writes a duplicate straight into the table.
