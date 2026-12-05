// shop-pc/installer/setup.test.ts — Setup.exe's script (fasolya.nsi): Microsoft's Visual C++ files, which PostgreSQL cannot start
// without, are installed before anything else; the program has closed before its files are replaced; and every sentence Setup shows is there in Arabic and English.
// It reads the script: Setup itself runs only on Windows (README.md, Known gaps).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const nsi = readFileSync(new URL("./fasolya.nsi", import.meta.url), "utf8").replace(/^\s*;.*$/gm, "");
const install = nsi.slice(nsi.indexOf('Section "Fasolya"'), nsi.indexOf("SectionEnd"));
const at = (s: string) => { const i = install.indexOf(s); assert.notEqual(i, -1, `Setup lost: ${s}`); return i; };

test("the Visual C++ files are installed before the database is made, and before a working shop PC is stopped", () => {
  const vc = at("vc_redist.x64.exe\" /install /quiet /norestart' $0");
  assert.ok(vc < at("first-run.ts"), "the database is made with them");
  assert.ok(vc < at('FasolyaService.exe" stopwait') && vc < at("net stop FasolyaPostgreSQL"), "refused by Windows: the shop works on");
  // any answer but installed (0), a newer one here (1638) and a restart finishes it (3010) stops Setup with its own words
  const after = install.slice(vc, at('FasolyaService.exe" stopwait'));
  assert.deepEqual([...after.matchAll(/\$0 != (\d+)/g)].map((m) => m[1]), ["0", "1638", "3010"]);
  assert.match(after, /MessageBox MB_ICONSTOP "\$\(VcFailed\)"\s+Abort/);
  assert.match(install, /File \/r \/x version \/x vc_redist\.x64\.exe /, "never left behind in Program Files");
});

// before: "stop" only asks and returns at once, so Setup replaced node.exe while the program still ran: "Error opening file for writing"
test("Setup, its first run and the uninstaller wait until the program has closed before they go on", () => {
  const firstRun = readFileSync(new URL("./first-run.ts", import.meta.url), "utf8");
  assert.deepEqual([...nsi.matchAll(/FasolyaService\.exe" (stop\w*)/g)].map((m) => m[1]), ["stopwait", "stopwait"]);
  assert.deepEqual([...firstRun.matchAll(/run\(exe, \["(stop\w*)"\]/g)].map((m) => m[1]), ["stopwait"]);
  assert.ok(at('FasolyaService.exe" stopwait') < at("net stop FasolyaPostgreSQL") && at("net stop FasolyaPostgreSQL") < at("File /r /x version"), "the program, its database, then the files");
  const un = nsi.slice(nsi.indexOf('Section "Uninstall"'));
  assert.ok(un.indexOf('FasolyaService.exe" stopwait') < un.indexOf('RMDir /r "$INSTDIR"'), "closed before its files are deleted");
});

test("every sentence Setup shows is there in Arabic and English", () => {
  const words = (lang: string) => [...nsi.matchAll(new RegExp(`^LangString (\\w+) \\$\\{LANG_${lang}\\} "[^"]+"`, "gm"))].map((m) => m[1]).sort();
  assert.ok(words("ENGLISH").includes("VcFailed"));
  assert.deepEqual(words("ARABIC"), words("ENGLISH"));
  for (const [, name] of nsi.matchAll(/"\$\((\w+)\)"/g)) assert.ok(words("ENGLISH").includes(name), name);
});
