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

// owner, 2026-12-22: "the shortcut icon was not my logo", nor was Setup.exe's
test("Fasolya's logo is on Setup.exe, its pages, the desktop shortcut and Windows' list of apps", () => {
  const art = (name: string) => readFileSync(new URL(`./windows/${name}`, import.meta.url));
  for (const what of ["MUI_ICON", "MUI_UNICON"]) assert.match(nsi, new RegExp(`^!define ${what} "windows\\\\fasolya\\.ico"`, "m"));
  // an icon file with every size Windows asks for, from the title bar to the big desktop icons
  const ico = art("fasolya.ico"), n = ico.readUInt16LE(4);
  assert.equal(ico.readUInt16LE(2), 1);
  const sizes = Array.from({ length: n }, (_, i) => { const e = 6 + 16 * i, at = ico.readUInt32LE(e + 12);
    assert.ok(at + ico.readUInt32LE(e + 8) <= ico.length, "each picture inside the file");
    return ico.readUInt8(e) || 256; });
  assert.deepEqual(sizes, [16, 24, 32, 48, 64, 128, 256]);
  // Setup's pages show only a plain 24-bit .bmp with the old 40-byte head
  for (const [name, w, h] of [["side.bmp", 164, 314], ["header.bmp", 150, 57], ["header-rtl.bmp", 150, 57]] as const) {
    assert.ok(nsi.includes(`"windows\\${name}"`), name);
    const b = art(name);
    assert.deepEqual([b.toString("latin1", 0, 2), b.readUInt32LE(14), b.readInt32LE(18), b.readInt32LE(22), b.readUInt16LE(28), b.length], ["BM", 40, w, h, 24, 54 + Math.ceil((w * 3) / 4) * 4 * h], name);
  }
  // the shortcut and the list of apps use the copy on the PC, there before they are made
  assert.ok(at('File "windows\\fasolya.ico"') < at('"IconFile" "$INSTDIR\\fasolya.ico"'));
  assert.ok(install.includes('"InternetShortcut" "IconIndex" "0"') && install.includes('"DisplayIcon" "$INSTDIR\\fasolya.ico"'));
});

test("every sentence Setup shows is there in Arabic and English", () => {
  const words = (lang: string) => [...nsi.matchAll(new RegExp(`^LangString (\\w+) \\$\\{LANG_${lang}\\} "[^"]+"`, "gm"))].map((m) => m[1]).sort();
  assert.ok(words("ENGLISH").includes("VcFailed"));
  assert.deepEqual(words("ARABIC"), words("ENGLISH"));
  for (const [, name] of nsi.matchAll(/"\$\((\w+)\)"/g)) assert.ok(words("ENGLISH").includes(name), name);
});
