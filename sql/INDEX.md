# SQL index

`sql/` is the source of truth for the database. Rules and change order: see [CLAUDE.md](../CLAUDE.md) section 4.

Start a new file by copying the `_template.sql` in the same folder.

## Tables (`tables/`)

_None yet._ Add one line per table under its group (the groups of the design notes list WHERE EACH
TABLE EXISTS: both, synced / both, not synced / cloud only / local only), the same group as its
`EXISTS ON` line: `- [table_name](tables/table_name.sql) — what it stores`

## RPC / stored functions (`rpc/`)

_None yet._ Add one line per function: `- [function_name](rpc/function_name.sql) — what it does`

## Trigger functions (`triggers/`)

_None yet._ Add one line per trigger function: `- [fn_name](triggers/fn_name.sql) — which table, when it fires, what it does`

## Migrations (`migrations/`)

Numbered update steps, run in order, never edited once run. Each starts with a comment: what it
changes, why, which `sql/` files it matches, and where it runs (`RUNS ON: both | cloud | local`).

_None yet._ Add one line per migration: `- [0001_what_changed](migrations/0001_what_changed.sql) — what it changes`
