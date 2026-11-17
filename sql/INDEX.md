# SQL index

`sql/` is the source of truth for the database. Rules and change order: see [CLAUDE.md](../CLAUDE.md) section 3.

Start a new file by copying the `_template.sql` in the same folder.

## Tables (`tables/`)

_None yet._ Add one line per table: `- [table_name](tables/table_name.sql) — what it stores`

## RPC / stored functions (`rpc/`)

_None yet._ Add one line per function: `- [function_name](rpc/function_name.sql) — what it does`

## Trigger functions (`triggers/`)

_None yet._ Add one line per trigger function: `- [fn_name](triggers/fn_name.sql) — which table, when it fires, what it does`
