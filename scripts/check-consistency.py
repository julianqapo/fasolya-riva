#!/usr/bin/env python3
"""Consistency check for the whole repo (CLAUDE.md sections 0 and 11).

Run automatically before every commit by .githooks/pre-commit, or by hand:
    python3 scripts/check-consistency.py
Exit code 0 = all good, 1 = problems found (each one printed with what to fix).

It catches mechanical drift only: edited migrations, references to rules that do not exist,
sql/ files missing their header lines, tables in the wrong place (sql/INDEX.md, WHERE EACH TABLE
EXISTS), tables without id_business, new rules on existing tables that could fail on old rows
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
RULES = ROOT / "sql" / "RULES.md"   # the shared database rules (moved from the design notes, 2026-11-22)
INDEX = ROOT / "sql" / "INDEX.md"   # holds WHERE EACH TABLE EXISTS, the one table list
problems = []


def tracked_text_files():
    """Every text file git knows about (tracked or new), so new docs are checked too."""
    out = subprocess.run(["git", "ls-files", "--cached", "--others", "--exclude-standard"],
                         cwd=ROOT, capture_output=True, text=True).stdout.splitlines()
    return [ROOT / f for f in out if f.endswith((".md", ".txt", ".sql")) and (ROOT / f).exists()]


# One-time exceptions approved by the owner: the exact content (sha256) an old migration may have.
# 0001 got two grants on 2026-11-22 (hosted Supabase could not hand functions to fasolya_api without
# them); no real database had run 0001 yet, only the dev project (rebuilt) and the throwaway test
# database. Tied to the hash, so any further edit to 0001 is refused again.
APPROVED_MIGRATION_EDITS = {
    "sql/migrations/0001_roles_privileges_auth.sql":
        "10fca3809a11d972ed8f2020e493f40c9db077f4606f179f4df6b155229f98d8",
}


def check_migrations_untouched():
    """A migration that already exists in the last commit may never be changed or deleted.
    Why: a database that already ran it never runs it again, so an edit makes databases differ."""
    changed = set()
    for args in (["git", "diff", "--cached", "--name-status", "HEAD"],
                 ["git", "diff", "--name-status", "HEAD"]):
        out = subprocess.run(args, cwd=ROOT, capture_output=True, text=True).stdout
        for line in out.splitlines():
            parts = line.split("\t")
            status, path = parts[0], parts[1]
            if path.startswith("sql/migrations/") and not status.startswith("A"):
                approved = APPROVED_MIGRATION_EDITS.get(path)
                if approved and (ROOT / path).exists() and \
                        hashlib.sha256((ROOT / path).read_bytes()).hexdigest() == approved:
                    continue
                changed.add(path)
    for path in sorted(changed):
        problems.append(f"{path}: an existing migration was changed or deleted. Never edit a "
                        f"migration; add a new numbered one instead (CLAUDE.md section 4).")


RULE_NAME = re.compile(r"\b([A-Z][A-Z\-]+(?: [A-Z][A-Z\-]+)* RULE)\b")


def check_rule_references(files):
    """Every 'SOMETHING RULE' used anywhere must be defined somewhere (followed by '(', ':'
    or '—', optionally after more capital words, e.g. 'PRIMARY KEY RULE FOR SYNC (')."""
    texts = {f: f.read_text(encoding="utf-8") for f in files}
    everything = "\n".join(texts.values())
    for f, text in texts.items():
        for name in sorted(set(RULE_NAME.findall(text))):
            defined = re.search(re.escape(name) + r"(?: [A-Z][A-Z ]*)?\s*(?:\(|:|—)", everything)
            if not defined:
                problems.append(f"{f.relative_to(ROOT)}: refers to '{name}', which is defined "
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
    text = INDEX.read_text(encoding="utf-8")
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
    m = re.search(r"^\s*NO ID_BUSINESS:(.*)$", RULES.read_text(encoding="utf-8"), re.M)
    if not m:
        problems.append("sql/RULES.md: the 'NO ID_BUSINESS:' line is missing (BUSINESS ISOLATION "
                        "RULE, point 1), so table files cannot be checked for id_business.")
        return set()
    return {name.strip().lower() for name in m.group(1).split(",") if name.strip()}


def check_sql_files():
    """Headers, the WHERE EACH TABLE EXISTS group, id_business, sql/INDEX.md and migration
    RUNS ON lines."""
    index = INDEX.read_text(encoding="utf-8")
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
        for f in sorted((ROOT / "sql" / folder).glob("*.sql")):
            if f.name.startswith("_"):
                continue  # templates
            rel = f.relative_to(ROOT)
            text = f.read_text(encoding="utf-8")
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


SAFE_FROM = 45   # SAFE CONSTRAINT RULE applies to migrations from 0045 on (older ones ran before it existed)


def check_safe_constraints():
    """SAFE CONSTRAINT RULE (CLAUDE.md section 4): a migration may not add a CHECK or foreign key to an
    existing table without NOT VALID, nor SET NOT NULL. Why: on a shop that already saved a row breaking
    it, the update fails and the server would not start. CREATE TABLE is fine: a new table has no rows."""
    for f in sorted((ROOT / "sql" / "migrations").glob("[0-9][0-9][0-9][0-9]_*.sql")):
        if int(f.name[:4]) < SAFE_FROM:
            continue
        code = re.sub(r"--[^\n]*", "", f.read_text(encoding="utf-8"))   # comments may mention anything
        for stmt in code.split(";"):
            s = " ".join(stmt.split()).upper()
            if not s.startswith("ALTER TABLE") and " ALTER TABLE " not in f" {s}":
                continue
            if re.search(r"\bADD (CONSTRAINT \S+ )?(CHECK|FOREIGN KEY)\b", s) and "NOT VALID" not in s:
                problems.append(f"{f.relative_to(ROOT)}: adds a CHECK or foreign key to an existing table without "
                                f"NOT VALID. Repair the rows that break it, then add it NOT VALID (SAFE CONSTRAINT RULE).")
            if "SET NOT NULL" in s:
                problems.append(f"{f.relative_to(ROOT)}: SET NOT NULL can fail on old rows. Use "
                                f"CHECK (col IS NOT NULL) NOT VALID after repairing them (SAFE CONSTRAINT RULE).")


def check_migration_has_attack_test():
    """ATTACK TEST RULE (sql/RULES.md): a change that adds a migration must also add or change an attack test in
    sql_test/attack/. Why: every database change is a new way in; without this a new table or function can ship
    with no test that tries to get around it, and every test would still pass."""
    paths = set()
    for args in (["git", "diff", "--cached", "--name-only", "HEAD"], ["git", "diff", "--name-only", "HEAD"],
                 ["git", "ls-files", "--others", "--exclude-standard"]):
        paths |= set(subprocess.run(args, cwd=ROOT, capture_output=True, text=True).stdout.splitlines())
    in_last_commit = set(subprocess.run(["git", "ls-tree", "--name-only", "HEAD", "sql/migrations/"], cwd=ROOT,
                                        capture_output=True, text=True).stdout.splitlines())
    new_migrations = sorted(x for x in paths
                            if x.startswith("sql/migrations/") and x not in in_last_commit and (ROOT / x).exists())
    if new_migrations and not any(x.startswith("sql_test/attack/") for x in paths):
        problems.append(f"{', '.join(new_migrations)}: a new migration with no new or changed attack test in "
                        f"sql_test/attack/. Add the tests that try to get around this change (ATTACK TEST RULE).")


def main():
    files = tracked_text_files()
    check_migrations_untouched()
    check_rule_references(files)
    check_sql_files()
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
    sys.exit(main())
