# Change history (`apps/staff/app/(shared)/logs/`)

What it is for: who changed what, and when: every change the database functions save (the log table). Reads only:
nobody can edit or delete this history. (Named "Activity log" until 2026-11-27; the studio's design calls it Change
history.)

- Who sees what: the database decides (LOG READ RULE): the owner and staff with `view_reports` see every change; other
  staff see only their own.
- Data: `shared/services/logs.ts` (`page`: list_logs; `people`): the log rows with who made each, sorted, counted and
  paged by the database (TABLE READ RULE); `customers.currencies` for amounts.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** Today, 7 days, 30 days (from midnight where the business is), and **Everyone ▾** (everyone's changes, the
  nightly check's included, or one person's).
- **Changes:** the shared Table (large screen: When, Who, What, Which, Change; Which is the record's number as staff see it, "#1000", never with a thousands comma), newest first with its arrow from the first
  load; a tap on a heading sorts every change of the period by it in the database, 50 load at a time. Change shows the
  first field with a value ("14,000 → 15,000 IQD", or "Name: Kebab"). Under it: "50 of 312 changes". Why: the page used
  to load 60 at a time with Load older, so a sort or a count saw only what was loaded.
- **The change picked** (the detail column; the first until one is tapped): when and who, "Changed a price #12", then
  field by field: a value saved, or was → now (crossed out → bold). A change that closed a bill reads "Closed a bill"
  (log-words `closesBill`; owner, 2026-12-07: "Changed a bill" hid that it was closed). Amounts in their currency, the currency by its code,
  the database's words in the person's language. Internal row numbers, whole old rows and photo file paths are left out.
  The words are shared (`shared/ui/log-words.ts`, keys table.*, action.*, field.*, value.* in shared/ui/i18n) with the
  switched-off shop PC's list of changes never sent, so both say an action the same way; one function (`logValue`) reads
  every value for both. A saved time shows as "Dec 8, 04:00" in the business's time zone; a closed bill's "Closed by"
  says how, in the base currency ("Put on debt 1,000 IQD", "Payment"), never the customer's or the payment's record
  number; a language by its own name and a unit in words. Every field shown has words in every language (a test checks
  FIELDS). Why (owner, 2026-12-07): "booked for: 2026-12-08T01:00:00+00:00" was London time, "settled: 1000, 5124" mixed a
  debt with Omar's customer number, and those field names showed in English on an Arabic screen.
  Every table a function writes to the history has its own words; a test (`shared/ui/log-words.test.ts`) reads every
  `fn_log` call in `sql/` and fails when one is missing. Why: a new photo once showed as "Added product img #1".
- The record-kind filter is gone: the studio's design has none, and the table sorts by What.

## Each device
Large screen: the table beside the change picked (340px column). Tablet: the changes as one list with its sort picker
beside it. Phone: the list, then the change with Back, each sliding in. Measured with no page scroll at 390×844, 820×1180
and 1180×820.
