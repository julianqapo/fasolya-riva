// shared/services/supabase/customer-photo.test.ts — the customer's own photo (customer.ts: setPhoto) leaves no file behind
// when it cannot be saved (2026-12-23). The old photo's path was read after the upload, outside the try that removes a
// refused file. Example: Lana's new photo reached the customer-photos bucket, reading her account timed out,
// customer.photo_path still named the old one, and the new file stayed in the bucket with nothing to remove it; her second
// try uploaded another. Reads the source: the order of the steps is the fix; the saving itself is tried on real rows in
// customer.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("./customer.ts", import.meta.url), "utf8");
const from = src.indexOf("async setPhoto(choice, file) {");
const setPhoto = src.slice(from, src.indexOf("async photoUrl(path)", from));

test("nothing is uploaded before every read that can fail: a failed read leaves no file in the bucket", () => {
  const upload = setPhoto.indexOf(".upload(");
  assert.ok(from > 0 && upload > 0, "setPhoto uploads the file");
  for (const read of ["auth.current()", "deviceLogin(client)", 'throw new DbError("INVALID_VALUE")'])
    assert.ok(setPhoto.indexOf(read) > 0 && setPhoto.lastIndexOf(read) < upload, `${read} comes before the upload`);
});

test("after the upload only the save can fail, and a refused save takes the new file away again", () => {
  const after = setPhoto.slice(setPhoto.indexOf(".upload("));
  const awaited = [...after.matchAll(/await (\w+)\(/g)].map((m) => m[1]);
  assert.deepEqual(awaited, ["api"], "the one awaited step after the upload is set_my_photo");
  assert.match(after, /try \{ await api\("set_my_photo", \{ p_choice: choice, p_path: path \}\); \}\s+catch \(e\) \{ if \(path\) void client\.storage\.from\("customer-photos"\)\.remove\(\[path\]\); throw e; \}/);
});
