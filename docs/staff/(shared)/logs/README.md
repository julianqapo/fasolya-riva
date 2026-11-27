# Activity log (`apps/staff/app/(shared)/logs/`)

What it is for: who changed what, and when: every change the database functions save (the log table). Reads only:
nobody can edit or delete this history.

- Who sees what: the database decides (LOG READ RULE): the owner and staff with `view_reports` see every change; other
  staff see only their own.
- Data: `shared/services/logs.ts` (`list`, `people`): reads `log` with who made each row (`staff`), newest first, 60 at a
  time; `customers.currencies` for amounts.

## What staff see and do
- **Header band:** Today, 7 days, 30 days, All.
- **Changes:** filters by who (everyone, a person, the system) and by what (the kinds of record in view); each change as
  "Added a bill payment", who and when. **Load older** for the next 60.
- **What changed:** the picked change, field by field: a value saved, or was → now (crossed out → bold). Amounts in their
  currency, the currency by its code, the database's words in the person's language (payment, damaged, cash…). Internal
  row numbers and whole old rows are left out: they mean nothing to a person.

## Each device
Large screen and tablet: the changes beside what changed (3 : 2). Phone: the changes fill the screen; a tapped one opens
as a sheet.
