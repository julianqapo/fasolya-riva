# Errors (`apps/admin/app/errors/`)

**For:** seeing what failed, where and how often. Reads only.

- **24 hours / 7 days / 30 days** (`err-period`), **Severity ▾** (`err-severity`: all, critical, warning), **Search** (the
  code, a business's name or link name). The table is `admin_list_errors`: one row per error code and business, its worst
  severity, how many times, the last time and its last message; "Critical: n" under it.
- A row (`err-row`) opens its last 20 rows (`admin_error_rows`): when, severity, where (local or cloud), the table and row,
  the message and the details as saved, wrapping, never cut.
