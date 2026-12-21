#!/usr/bin/env python3
"""Consistency check for the whole repo (CLAUDE.md sections 0 and 11).

Run automatically before every commit by .githooks/pre-commit, or by hand:
    python3 scripts/check-consistency.py            the whole folder, as it is on disk
    python3 scripts/check-consistency.py --staged   only what this commit will hold (the hook uses this)
    python3 scripts/check-consistency.py --table-groups   prints WHERE EACH TABLE EXISTS as JSON {table: [group]}, for
                                                         sql_test/run.sh's SYNC QUEUE GUARD (it checks nothing)
Exit code 0 = all good, 1 = problems found (each one printed with what to fix).

--staged (owner, 2026-12-01): the repo as the commit will hold it: the files already committed plus what is staged,
read from git's staging area, never another session's unfinished files on disk. Why: several sessions work in this
folder at once; one session's half-written migration, not yet listed in sql/INDEX.md, blocked every other session's
commit of its own finished files.

It catches mechanical drift only: edited migrations, references to rules that do not exist,
sql/ files missing their header lines, tables in the wrong place (sql/INDEX.md, WHERE EACH TABLE
EXISTS), a synced table without its sync queue trigger (SYNC QUEUE GUARD), tables without id_business, new rules on existing tables that could fail on old rows
(SAFE CONSTRAINT RULE), a new migration without a new or changed attack test (ATTACK TEST RULE).
It cannot tell when two
files say different things in meaning; that stays the job of CLAUDE.md section 11.
"""
import hashlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
problems = []
STAGED = "--staged" in sys.argv


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout


def listed():
    """The repo's files (paths from its root): as the commit will hold them with --staged, else as they are on disk."""
    if STAGED:
        return git("ls-files", "--cached").splitlines()
    return [f for f in git("ls-files", "--cached", "--others", "--exclude-standard").splitlines() if (ROOT / f).exists()]


def read(rel):
    """A file's text: its staged copy with --staged (what the commit will hold), else the file on disk."""
    if STAGED:
        return subprocess.run(["git", "show", f":{rel}"], cwd=ROOT, capture_output=True).stdout.decode("utf-8")
    return (ROOT / rel).read_text(encoding="utf-8")


def in_folder(folder, pattern=r".*\.sql"):
    """The files directly in a folder (no subfolders), by name, sorted."""
    pre = folder.rstrip("/") + "/"
    return sorted(f for f in listed() if f.startswith(pre) and "/" not in f[len(pre):] and re.fullmatch(pattern, f[len(pre):]))


def tracked_text_files():
    """Every text file git knows about (tracked or new; with --staged, as the commit will hold it)."""
    return [f for f in listed() if f.endswith((".md", ".txt", ".sql"))]


# One-time exceptions approved by the owner: the exact content (sha256) an old migration may have.
# 0001 got two grants on 2026-11-22 (hosted Supabase could not hand functions to fasolya_api without
# them); no real database had run 0001 yet, only the dev project (rebuilt) and the throwaway test
# database. Tied to the hash, so any further edit to 0001 is refused again.
APPROVED_MIGRATION_EDITS = {
    "sql/migrations/0001_roles_privileges_auth.sql":
        "10fca3809a11d972ed8f2020e493f40c9db077f4606f179f4df6b155229f98d8",
    # 0018 (owner, 2026-12-20): granted every function in "extensions"; a new Supabase project keeps functions there the
    # migration role may not grant, so the production project could not be built. Now only pgcrypto's, all it needed.
    "sql/migrations/0018_extensions_execute.sql":
        "f5a88111c034552e2d0abda6f99a2e625557c2751f43fb8a73e2ef126fe1722b",
}


def check_migrations_untouched():
    """A migration that already exists in the last commit may never be changed or deleted.
    Why: a database that already ran it never runs it again, so an edit makes databases differ."""
    changed = set()
    runs = [["git", "diff", "--cached", "--name-status", "HEAD"]] + ([] if STAGED else [["git", "diff", "--name-status", "HEAD"]])
    for args in runs:
        out = subprocess.run(args, cwd=ROOT, capture_output=True, text=True).stdout
        for line in out.splitlines():
            parts = line.split("\t")
            status, path = parts[0], parts[1]
            if path.startswith("sql/migrations/") and not status.startswith("A"):
                approved = APPROVED_MIGRATION_EDITS.get(path)
                if approved and hashlib.sha256(read(path).encode("utf-8")).hexdigest() == approved:
                    continue
                changed.add(path)
    for path in sorted(changed):
        problems.append(f"{path}: an existing migration was changed or deleted. Never edit a "
                        f"migration; add a new numbered one instead (CLAUDE.md section 4).")


RULE_NAME = re.compile(r"\b([A-Z][A-Z\-]+(?: [A-Z][A-Z\-]+)* RULE)\b")


def check_rule_references(files):
    """Every 'SOMETHING RULE' used anywhere must be defined somewhere (followed by '(', ':'
    or '—', optionally after more capital words, e.g. 'PRIMARY KEY RULE FOR SYNC (')."""
    texts = {f: read(f) for f in files}
    everything = "\n".join(texts.values())
    for f, text in texts.items():
        for name in sorted(set(RULE_NAME.findall(text))):
            defined = re.search(re.escape(name) + r"(?: [A-Z][A-Z ]*)?\s*(?:\(|:|—)", everything)
            if not defined:
                problems.append(f"{f}: refers to '{name}', which is defined "
                                f"nowhere. Point to the real rule, or define it.")


def header_value(text, label):
    """Value after '-- LABEL:' in a sql header; if empty there, the next comment line."""
    lines = text.splitlines()
    for i, line in enumerate(lines):
        m = re.match(r"--\s*" + re.escape(label) + r":\s*(.*)", line)
        if m:
            value = m.group(1).strip()
            if not value and i + 1 < len(lines):
                value = lines[i + 1].lstrip("-").strip()
            return value
    return None


GROUPS = {"both, synced": "1", "both, not synced": "2", "cloud only": "3", "local only": "4"}


def table_groups():
    """Read the ONE list (sql/INDEX.md, WHERE EACH TABLE EXISTS): table name -> group number."""
    text = read("sql/INDEX.md")
    start = text.index("WHERE EACH TABLE EXISTS — the ONE list")
    end = text.index("FUNCTIONS AND TRIGGERS follow", start)
    found, group = {}, None
    for line in text[start:end].splitlines():
        m = re.match(r"\s*([1-4])\. (BOTH|CLOUD|LOCAL)", line)
        if m:
            group = m.group(1)
        if group and not line.strip().startswith("--"):
            # only the names before any '(' explanation on the line
            for word in re.findall(r"[A-Za-z_]+", line.split("(")[0]):
                found.setdefault(word.lower(), set()).add(group)
    return found


def check_not_synced_reasons():
    """SYNC QUEUE GUARD (sql/RULES.md): a table in groups 2 to 4 of WHERE EACH TABLE EXISTS is never copied by the sync
    queue, so its line must say why, in brackets after its name. Why: a new table put there only to make the guard pass
    would stay on one server for good, silently; a reason on the line makes that a choice someone wrote down."""
    text = read("sql/INDEX.md")
    start = text.index("WHERE EACH TABLE EXISTS — the ONE list")
    end = text.index("FUNCTIONS AND TRIGGERS follow", start)
    group = None
    for line in text[start:end].splitlines():
        m = re.match(r"\s*([1-4])\. (BOTH|CLOUD|LOCAL)", line)
        if m:
            group = m.group(1)
        if group in ("2", "3", "4") and line.strip().startswith("- ") and "(" not in line:
            problems.append(f"sql/INDEX.md, WHERE EACH TABLE EXISTS: '{line.strip()}' is not synced and does not say "
                            f"why. Write the reason in brackets on its line, or put it in group 1 (SYNC QUEUE GUARD).")


def check_synced_tables_queued():
    """SYNC QUEUE GUARD (sql/RULES.md), on every commit: every table in group 1 (both, synced) of WHERE EACH TABLE EXISTS
    gets its sync queue trigger (a_sync_enqueue) from a migration that runs on the shop PC, and no later migration drops
    it. Why here too (owner, 2026-12-19): the database test that checks it (sql_test/70_sync.sql) runs only with
    sql_test/run.sh, so a commit made without running it could add a synced table the queue never copies, and its rows
    would stay on the shop PC only. Example: the printer table (0208) without its trigger; a new shop PC knew no printer."""
    tables = {Path(f).stem for f in in_folder("sql/tables") if not Path(f).name.startswith("_")}
    synced = sorted(t for t, g in table_groups().items() if g == {"1"} and t in tables)
    queued = set()
    for rel in in_folder("sql/migrations", r"[0-9]{4}_.*\.sql"):
        text = read(rel)
        code = re.sub(r"--[^\n]*", "", text)   # comments may mention anything
        if "a_sync_enqueue" not in code:
            continue
        if (header_value(text, "RUNS ON") or "").startswith("local"):
            queued |= set(re.findall(r"CREATE TRIGGER a_sync_enqueue\s[^;]*?\bON\s+public\.(\w+)", code))
            if re.search(r"CREATE TRIGGER a_sync_enqueue\s[^;]*%I", code):   # one statement for a list of tables (0009)
                for names in re.findall(r"ARRAY\[([^\]]*)\]", code):
                    queued |= set(re.findall(r"'(\w+)'", names))
        queued -= set(re.findall(r"DROP TRIGGER\s+(?:IF EXISTS\s+)?a_sync_enqueue\s+ON\s+public\.(\w+)", code))
    for t in synced:
        if t not in queued:
            problems.append(f"sql/INDEX.md: '{t}' is synced (group 1) but no 'RUNS ON: local' migration creates its sync "
                            f"queue trigger: CREATE TRIGGER a_sync_enqueue AFTER INSERT OR UPDATE OR DELETE ON public.{t} "
                            f"FOR EACH ROW EXECUTE FUNCTION public.fn_sync_enqueue() (SYNC QUEUE GUARD).")


HEADINGS = {"### both, synced": "1", "### both, not synced": "2", "### cloud only": "3",
            "### local only": "4"}


def index_heading_groups(index):
    """Group of each '- [table](tables/table.sql)' line under the '### ...' headings of
    sql/INDEX.md's Tables part: table name -> group number."""
    found, group = {}, None
    for line in index.splitlines():
        if line.startswith("## "):
            group = None
        if line.lower().strip() in HEADINGS:
            group = HEADINGS[line.lower().strip()]
        m = re.match(r"- \[([a-z_]+)\]\(tables/", line)
        if m and group:
            found[m.group(1)] = group
    return found


def tables_without_business():
    """Read the ONE list of tables that have no id_business: the 'NO ID_BUSINESS:' line of the
    BUSINESS ISOLATION RULE, point 1, in sql/RULES.md."""
    m = re.search(r"^\s*NO ID_BUSINESS:(.*)$", read("sql/RULES.md"), re.M)
    if not m:
        problems.append("sql/RULES.md: the 'NO ID_BUSINESS:' line is missing (BUSINESS ISOLATION "
                        "RULE, point 1), so table files cannot be checked for id_business.")
        return set()
    return {name.strip().lower() for name in m.group(1).split(",") if name.strip()}


def check_sql_files():
    """Headers, the WHERE EACH TABLE EXISTS group, id_business, sql/INDEX.md and migration
    RUNS ON lines."""
    index = read("sql/INDEX.md")
    groups = table_groups()
    headings = index_heading_groups(index)
    no_business = tables_without_business()
    required = {
        "tables": ["EXISTS ON", "PURPOSE", "USED BY", "RELATIONSHIPS", "FIELDS", "TRIGGERS",
                   "FUNCTIONS", "RULES"],
        "rpc": ["RUNS ON", "PURPOSE", "LOCKS", "CHECKS", "ERRORS"],   # CHECKS: REQUEST VALIDATION RULE
        "triggers": ["RUNS ON", "PURPOSE", "LOCKS", "ERRORS"],
    }
    for folder in ("tables", "rpc", "triggers", "migrations"):
        for rel in in_folder(f"sql/{folder}"):
            f = Path(rel)
            if f.name.startswith("_"):
                continue  # templates
            text = read(rel)
            if f.name not in index:
                problems.append(f"{rel}: not listed in sql/INDEX.md. Add one line for it.")
            if folder == "migrations":
                runs = header_value(text, "RUNS ON")
                if runs not in ("both", "cloud", "local"):
                    problems.append(f"{rel}: first comment needs 'RUNS ON: both | cloud | local' "
                                    f"(CLAUDE.md section 4).")
                continue
            for label in required[folder]:
                if header_value(text, label) in (None, ""):
                    problems.append(f"{rel}: header line '{label}:' is missing or empty "
                                    f"(see sql/{folder}/_template.sql).")
            # LOCK BEFORE READ RULE: a LOCKS line must say what the body really locks. Why: the copied phrase
            # "the changed row FOR UPDATE" sat on 14 functions that lock no row, so a reader trusted a lock
            # that was not there (cancel_expenditure reads the row it cancels without one).
            locks = re.search(r"(?m)^-- LOCKS:.*(?:\n--\s{4,}\S.*)*", text)
            body = "\n".join(x for x in text.splitlines() if not x.lstrip().startswith("--"))
            if locks and "the changed row FOR UPDATE" in " ".join(locks.group(0).split()) and "FOR UPDATE" not in body:
                problems.append(f"{rel}: 'LOCKS:' says 'the changed row FOR UPDATE' but the body takes no "
                                f"FOR UPDATE. Write what it really locks (LOCK BEFORE READ RULE).")
            if folder == "tables":
                name = f.stem.lower()
                listed = groups.get(name, set())
                if len(listed) != 1:
                    problems.append(f"{rel}: table '{name}' must be in exactly one group of WHERE "
                                    f"EACH TABLE EXISTS (sql/INDEX.md); found in {len(listed)}.")
                exists_on = (header_value(text, "EXISTS ON") or "").lower()
                if listed and GROUPS.get(exists_on) not in listed:
                    problems.append(f"{rel}: 'EXISTS ON: {exists_on}' does not match its group in "
                                    f"WHERE EACH TABLE EXISTS.")
                if listed and headings.get(name) not in listed:
                    problems.append(f"{rel}: its line in sql/INDEX.md is not under the heading of "
                                    f"its group in WHERE EACH TABLE EXISTS.")
                # a real column line in CREATE TABLE; header comment lines start with '--'
                if name not in no_business and not re.search(r"(?m)^\s*id_business\s", text):
                    problems.append(f"{rel}: table '{name}' has no id_business column. Every table "
                                    f"that belongs to a business needs one (sql/RULES.md, "
                                    f"BUSINESS ISOLATION RULE); only the tables on its "
                                    f"'NO ID_BUSINESS:' line may go without.")
                # ADMIN TABLE RULE (sql/RULES.md): a table that points to an admin is an admin table, named admin_, and
                # every admin table is cloud only. Why: the owner tells them apart from the businesses' tables by name.
                if re.search(r"(?m)^\s*id_admin_user\w*\s", text) and not name.startswith("admin_"):
                    problems.append(f"{rel}: table '{name}' points to an admin (id_admin_user) but its name does "
                                    f"not start with admin_ (sql/RULES.md, ADMIN TABLE RULE).")
                if name.startswith("admin_") and exists_on != "cloud only":
                    problems.append(f"{rel}: admin table '{name}' must be 'EXISTS ON: cloud only' "
                                    f"(sql/RULES.md, ADMIN TABLE RULE).")


SAFE_FROM = 45   # SAFE CONSTRAINT RULE applies to migrations from 0045 on (older ones ran before it existed)


def check_safe_constraints():
    """SAFE CONSTRAINT RULE (CLAUDE.md section 4): a migration may not add a CHECK or foreign key to an
    existing table without NOT VALID, nor SET NOT NULL. Why: on a shop that already saved a row breaking
    it, the update fails and the server would not start. CREATE TABLE is fine: a new table has no rows."""
    for rel in in_folder("sql/migrations", r"[0-9]{4}_.*\.sql"):
        f = Path(rel)
        if int(f.name[:4]) < SAFE_FROM:
            continue
        code = re.sub(r"--[^\n]*", "", read(rel))   # comments may mention anything
        for stmt in code.split(";"):
            s = " ".join(stmt.split()).upper()
            if not s.startswith("ALTER TABLE") and " ALTER TABLE " not in f" {s}":
                continue
            if re.search(r"\bADD (CONSTRAINT \S+ )?(CHECK|FOREIGN KEY)\b", s) and "NOT VALID" not in s:
                problems.append(f"{rel}: adds a CHECK or foreign key to an existing table without "
                                f"NOT VALID. Repair the rows that break it, then add it NOT VALID (SAFE CONSTRAINT RULE).")
            if "SET NOT NULL" in s:
                problems.append(f"{rel}: SET NOT NULL can fail on old rows. Use "
                                f"CHECK (col IS NOT NULL) NOT VALID after repairing them (SAFE CONSTRAINT RULE).")


def check_migration_has_attack_test():
    """ATTACK TEST RULE (sql/RULES.md): a change that adds a migration must also add or change an attack test in
    sql_test/attack/. Why: every database change is a new way in; without this a new table or function can ship
    with no test that tries to get around it, and every test would still pass."""
    paths = set()
    runs = [["git", "diff", "--cached", "--name-only", "HEAD"]] if STAGED else \
        [["git", "diff", "--cached", "--name-only", "HEAD"], ["git", "diff", "--name-only", "HEAD"], ["git", "ls-files", "--others", "--exclude-standard"]]
    for args in runs:
        paths |= set(subprocess.run(args, cwd=ROOT, capture_output=True, text=True).stdout.splitlines())
    in_last_commit = set(subprocess.run(["git", "ls-tree", "--name-only", "HEAD", "sql/migrations/"], cwd=ROOT,
                                        capture_output=True, text=True).stdout.splitlines())
    new_migrations = sorted(x for x in paths
                            if x.startswith("sql/migrations/") and x not in in_last_commit and x in set(listed()))
    if new_migrations and not any(x.startswith("sql_test/attack/") for x in paths):
        problems.append(f"{', '.join(new_migrations)}: a new migration with no new or changed attack test in "
                        f"sql_test/attack/. Add the tests that try to get around this change (ATTACK TEST RULE).")


def main():
    files = tracked_text_files()
    check_migrations_untouched()
    check_rule_references(files)
    check_sql_files()
    check_not_synced_reasons()
    check_synced_tables_queued()
    check_safe_constraints()
    check_migration_has_attack_test()
    if problems:
        print("Consistency check FAILED. Fix these before committing (CLAUDE.md section 11):\n")
        for p in problems:
            print(" - " + p)
        print("\nNever skip this check with --no-verify. If the check itself is wrong, fix the "
              "check, with the owner's OK.")
        return 1
    print("Consistency check passed.")
    return 0


if __name__ == "__main__":
    if "--table-groups" in sys.argv:   # for sql_test/run.sh: the ONE list, read by the same code that checks it
        import json
        print(json.dumps({name: sorted(g) for name, g in table_groups().items()}, sort_keys=True))
        sys.exit(0)
    sys.exit(main())
