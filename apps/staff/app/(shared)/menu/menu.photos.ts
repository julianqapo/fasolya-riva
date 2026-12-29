// apps/staff/app/(shared)/menu/menu.photos.ts — the photos of the product in the Menu page's detail column (owner,
// 2026-11-27, as designed in parked/apple-design/studio.html): its photos (at most 3, the main one first), the window to
// add one (a photo from this device, turned, cropped to the square customers see, given a look in the editor, then made
// small and WebP before it is saved: IMAGE SYNC RULE; owner, 2026-12-13) and the window of one photo with Remove. Data only through useServices() (CLAUDE.md section 5). No JSX.
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { MenuPhoto } from "@fasolya/services/menu";
import { NO_EDIT, clamp, renderEdit, type PhotoEdit } from "@fasolya/ui/photo-edit";
import { useToast } from "@fasolya/ui/components/Toast";
import { useRecord } from "@fasolya/ui/record";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** The photo codes this part has words for; the rest are the page's (errorKey). */
const imageCode = (e: unknown) => {
  const c = (e as { code?: unknown })?.code;
  return c === "IMAGE_UNREADABLE" || c === "IMAGE_TOO_BIG" ? c : errorCode(e);
};

/** An upload can take longer than a click: a phone on the shop's Wi-Fi sending 300 KB. */
const UPLOAD_MS = 30_000;

export function usePhotos(t: T, idProduct: number | null, productName: string) {
  const { db } = useServices();
  const toast = useToast();
  // the photos shown only under the product they were read for, else their placeholders (useRecord, CLAUDE.md section 9:
  // ONE RECORD, ITS OWN ANSWER); no product shown: none
  const record = useRecord(idProduct, (id) => withTimeout(db.menu.photos(id)));
  const photos: MenuPhoto[] | null = idProduct === null ? [] : record.data;
  const loadError = record.error ? errorCode(record.error) : null;
  const load = record.reload;
  // the add window pins the product it was opened for (ONE RECORD, ITS OWN ANSWER), so a background reload changing the
  // first row behind the window can never upload the photo onto another dish
  const [adding, setAdding] = useState<{ idProduct: number; productName: string; from: DOMRect | null; file: Blob | null; preview: string | null;
    size: { w: number; h: number } | null; edit: PhotoEdit } | null>(null);
  const [viewing, setViewing] = useState<{ productName: string; photo: MenuPhoto; from: DOMRect | null } | null>(null);
  const [busy, setBusy] = useState(false);   // one tap = one request
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const pickSeq = useRef(0);
  const [problem, setProblem] = useState<string | null>(null);

  // a preview link made for the picked file is let go when the window closes or another file is picked
  useEffect(() => () => { if (adding?.preview) URL.revokeObjectURL(adding.preview); }, [adding?.preview]);

  const openAdd = useCallback((from: DOMRect | null) => {
    if (idProduct === null) return;
    pickSeq.current++;
    setProblem(null); setAdding({ idProduct, productName, from, file: null, preview: null, size: null, edit: NO_EDIT });
  }, [idProduct, productName]);
  const pickFile = useCallback(async (file: File | null) => {
    if (!file || busyRef.current) return;
    const seq = ++pickSeq.current;
    setProblem(null);
    try {
      // read once to know it is a picture and its size (after the camera's own turn, as the preview shows it)
      const bitmap = await createImageBitmap(file).catch(() => { throw { code: "IMAGE_UNREADABLE" }; });
      const size = { w: bitmap.width, h: bitmap.height };
      bitmap.close();
      if (seq !== pickSeq.current) return;
      setAdding((a) => (a ? { ...a, file, preview: URL.createObjectURL(file), size, edit: NO_EDIT } : null));
    } catch (e) { if (seq === pickSeq.current) setProblem(imageCode(e)); }
  }, []);
  /** Changes the edit of the photo picked, kept inside the photo (clamp). */
  const editPhoto = useCallback((change: (e: PhotoEdit, w: number, h: number) => PhotoEdit) => {
    setAdding((a) => a?.size ? { ...a, edit: clamp(a.size.w, a.size.h, change(a.edit, a.size.w, a.size.h)) } : a);
  }, []);
  const saveAdd = useCallback(async () => {
    if (busyRef.current) return;
    if (!adding?.file) return setProblem("PHOTO_REQUIRED");
    const targetId = adding.idProduct, targetName = adding.productName;
    setBusyNow(true); setProblem(null);
    try {
      let small: Blob;
      try { small = await renderEdit(adding.file, adding.edit); } catch (e) { setProblem(imageCode(e)); return; }
      await withTimeout(db.menu.addPhoto(targetId, small), UPLOAD_MS);
      toast(t("photo.added", { name: targetName }));
      setAdding(null);
      await load();
    } catch (e) {
      const code = errorCode(e);
      setProblem(code);
      if (code === "MAX_IMAGES") void load();   // another device added one meanwhile: show the three there are
    } finally { setBusyNow(false); }
  }, [adding, db, toast, t, load, setBusyNow]);

  const remove = useCallback(async () => {
    if (!viewing || busyRef.current) return;
    const targetName = viewing.productName;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.menu.removePhoto(viewing.photo.id));
      toast(t("photo.removed", { name: targetName }));
      setViewing(null);
      await load();
    } catch (e) {
      const code = errorCode(e);
      setProblem(code);
      if (code === "NOT_FOUND") { setViewing(null); void load(); }   // removed on another device already
    } finally { setBusyNow(false); }
  }, [viewing, db, toast, t, load, setBusyNow]);

  return {
    photos, loadError, retry: () => void record.retry(), reload: load, full: (photos?.length ?? 0) >= 3,
    adding, openAdd, pickFile, editPhoto, saveAdd, closeAdd: () => { if (!busyRef.current) { pickSeq.current++; setAdding(null); } },
    viewing, view: (photo: MenuPhoto, from: DOMRect | null) => { setProblem(null); setViewing({ productName, photo, from }); },
    closeView: () => { if (!busyRef.current) setViewing(null); }, remove, busy, problem,
  };
}
