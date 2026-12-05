// apps/staff/app/error-pages.test.ts — guards for the staff app's error boundary (CLAUDE.md section 9; added 2026-12-02,
// when the staff app was found without one): error.tsx draws "Something went wrong" with Try again in the staff shell,
// global-error.tsx catches a crash of what every page sits in, both in the four languages with their help. And for a sign-in
// that could not be checked (not-checked.tsx): never the login page, always a way on and a way out.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { helpKeys } from "@fasolya/ui/help";
import { crashedHelp, notCheckedHelp } from "./error-help.ts";

const read = (f: string) => readFileSync(`apps/staff/app/${f}`, "utf8");

test("a crashed page shows Something went wrong with Try again, inside the staff shell", () => {
  const src = read("error.tsx");
  assert.match(src, /^"use client";/, "error.tsx must be a client component (Next.js)");
  assert.match(src, /<StaffShell\b/, "the side menu stays, so the waiter can open another page");
  assert.match(src, /onClick=\{reset\}/, "Try again draws the page again");
  assert.match(src, /console\.error/, "an unforeseen crash is logged for the developer");
});

test("a crash of the whole app has its own page, with its own <html> and the layout's colours", () => {
  const src = read("global-error.tsx");
  assert.match(src, /^"use client";/);
  assert.match(src, /<html\b[\s\S]*<body\b/, "global-error replaces the root layout, so it brings <html> and <body>");
  assert.match(src, /from "\.\/boot\.ts"/, "the same theme CSS and boot script as layout.tsx");
  assert.match(src, /location\.reload\(\)/, "Try again reloads the app");
  assert.match(read("layout.tsx"), /from "\.\/boot\.ts"/, "layout.tsx and global-error.tsx share boot.ts");
});

test("the error page's words and every help text exist in every language", () => {
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(`shared/ui/i18n/${lang}.json`, "utf8")) as Record<string, string>;
    for (const key of ["crashed.title", "crashed.sub", "crashed.line", "try_again", ...helpKeys(crashedHelp),
      "signin_check.title", "signin_check.sub", "error.CLOUD_UNREACHABLE", "error.EMERGENCY_CLOSED", "error.OFFLINE", "error.TIMEOUT", "error.UNKNOWN", "error.DATABASE_AWAY", "error.DATABASE_BUSY",
      ...helpKeys(notCheckedHelp)])
      assert.ok(words[key], `shared/ui/i18n/${lang}.json has no "${key}"`);
  }
});

test("the help explains every button the two pages draw", () => {
  for (const [file, help] of [["error.tsx", crashedHelp], ["not-checked.tsx", notCheckedHelp]] as const) {
    const ids = new Set(help.buttons.map((b) => b.id));
    for (const m of read(file).matchAll(/data-help="([^"]+)"/g)) assert.ok(ids.has(m[1]), `${file}: "${m[1]}" is not in error-help.ts`);
    for (const id of ["install-app", "sidebar-toggle", "sign-out"]) assert.ok(ids.has(id), `the shell's "${id}" is not in ${file}'s help`);
  }
});

test("a sign-in that could not be checked is never \"signed out\": the gate shows it with Try again and Log in again", () => {
  const session = read("session.tsx");
  assert.match(session, /checkSignIn\(\(\) => auth\.current\(\)\)/);
  assert.equal(session.match(/auth\.current\(\)/g)?.length, 1, "read in one place only");
  assert.match(session, /if \(r\.failed\) setFailed\(r\.failed\); else take\(/, "a failed check changes nobody's session and is not ready");
  const gate = read("auth-gate.tsx");
  assert.match(gate, /ready && !session\) router\.replace\(`\/login/, "the login only once it is known that nobody is signed in");
  assert.match(gate, /failed\) return <NotChecked/);
  assert.match(read("not-checked.tsx"), /run\("login", signOut\)/, "a cause that never passes must not trap anyone");
});
