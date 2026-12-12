// shared/ui/brand/favicon.test.ts — every app folder that serves the logo (icon.svg) also serves a real favicon.ico, made by
// icons.mjs: an icon file holding the 16, 32 and 48px logo. Why: browsers and icon services look at /favicon.ico first, and
// go.fasolya.com's opened a page, so Google Password Manager showed a grey globe beside the saved passkey (owner, 2026-12-12).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname } from "node:path";
import { globSync } from "node:fs";

const folders = ["apps/customer/public/icon.svg", "apps/website/public/icon.svg", "apps/staff/public/brand/icon.svg",
  ...globSync("apps/staff/public/types/*/icon.svg")].map(dirname);

test("every folder with the logo has its favicon.ico", () => {
  assert.ok(folders.length >= 4, "the customer app, the website, the staff app's neutral and each type's folder");
  for (const f of folders) assert.ok(existsSync(`${f}/favicon.ico`), `${f}/favicon.ico: run python3 shared/ui/brand/make.py`);
});

for (const f of folders) test(`${f}/favicon.ico is an icon file with the 16, 32 and 48px logo`, () => {
  const b = readFileSync(`${f}/favicon.ico`);
  assert.equal(b.readUInt16LE(0), 0); assert.equal(b.readUInt16LE(2), 1, "an icon, not a page");
  const n = b.readUInt16LE(4), sizes: number[] = [];
  for (let i = 0; i < n; i++) {
    const e = 6 + 16 * i, size = b.readUInt8(e), length = b.readUInt32LE(e + 8), at = b.readUInt32LE(e + 12);
    assert.ok(at + length <= b.length, "each picture inside the file");
    assert.equal(b.subarray(at + 1, at + 4).toString("latin1"), "PNG", `the ${size}px picture is a PNG`);
    assert.equal(b.readUInt32BE(at + 16), size, `the ${size}px picture is ${size}px wide`);
    sizes.push(size);
  }
  assert.deepEqual(sizes, [16, 32, 48]);
});
