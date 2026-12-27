# Instructions for AI agents

STOP. Before reading or changing any code in this repo, read [CLAUDE.md](CLAUDE.md) completely
and follow every rule in it. It applies to all AI agents and tools, not only Claude.

Above all: any change must update every file in the repo that mentions what you changed, in the
same change (CLAUDE.md section 11, STRICT RULE). Search the whole repo before you finish.
When two files disagree, stop and ask the owner (CLAUDE.md section 0).

Before any screen work, read CLAUDE.md section 6, STRICT SCREEN RULES, and check every line of it before you
report (CLAUDE.md section 0, step 10).

Never use dummy data: screens and tests use real rows from a database, made through the real functions as a real
business would (CLAUDE.md section 0, NO DUMMY DATA RULE).

Everything from outside is checked before it is used, and everything that can fail is handled: nothing may stop a program
(CLAUDE.md section 9, NOTHING STOPS THE PROGRAM).

The parts of the app are connected: before any fix, find every caller and reader of what you change, and make sure each
still works after it (CLAUDE.md section 0, A FIX BREAKS NOTHING ELSE).

Every commit runs `scripts/check-consistency.py`. Never skip it (`--no-verify`).

(This file only points to CLAUDE.md so the rules live in one place and never drift.)

Never guess: before saying what a table, field, function, page or button means or does, read its file (and, for what a
person sees, the page's view and `i18n/` words); if the repo does not say, report it as not found and ask (CLAUDE.md
section 0, NEVER GUESS — READ FIRST).

Whenever you change or replace code, remove the unused legacy code (dead fallbacks, wrappers, UI, i18n, help, tests, docs,
and obsolete SQL RPCs per Database rules #1) in the same change so it never misleads future developers (CLAUDE.md
section 0, REMOVE UNUSED LEGACY CODE).
