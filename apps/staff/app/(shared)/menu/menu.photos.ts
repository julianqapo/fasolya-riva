// apps/staff/app/(shared)/menu/menu.photos.ts — the photos of the product in the Menu page's detail column (owner,
// 2026-11-27, as designed in parked/apple-design/studio.html): its photos (at most 3, the main one first), the window to
// add one (a photo from this device, made small and WebP before it is saved: IMAGE SYNC RULE) and the window of one
// photo with Remove. Data only through useServices() (CLAUDE.md section 5). No JSX.
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { MenuPhoto } from "@fasolya/services/menu";
import { toWebp } from "@fasolya/ui/to-webp";
import { useToast } from "@fasolya/ui/components/Toast";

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
  const [photos, setPhotos] = useState<MenuPhoto[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const asked = useRef(0);
  // the add window: the file picked and its preview, until Save
  const [adding, setAdding] = useState<{ from: DOMRect | null; file: Blob | null; preview: string | null } | null>(null);
  const [viewing, setViewing] = useState<{ photo: MenuPhoto; from: DOMRect | null } | null>(null);
  const [busy, setBusy] = useState(false);   // one tap = one request
  const [problem, setProblem] = useState<string | null>(null);

  const load = useCallback(async () => {
    const n = ++asked.current;
    if (idProduct === null) { setPhotos([]); return; }
    setPhotos(null); setLoadError(null);
    try { const p = await withTimeout(db.menu.photos(idProduct)); if (n === asked.current) setPhotos(p); }
    catch (e) { if (n === asked.current) setLoadError(errorCode(e)); }
  }, [db, idProduct]);
  useEffect(() => { void load(); }, [load]);
  // a preview link made for the picked file is let go when the window closes or another file is picked
  useEffect(() => () => { if (adding?.preview) URL.revokeObjectURL(adding.preview); }, [adding?.preview]);

  const openAdd = useCallback((from: DOMRect | null) => { setProblem(null); setAdding({ from, file: null, preview: null }); }, []);
  const pickFile = useCallback(async (file: File | null) => {
    if (!file) return;
    setProblem(null);
    try {
      const small = await toWebp(file);
      setAdding((a) => a && { ...a, file: small, preview: URL.createObjectURL(small) });
    } catch (e) { setProblem(imageCode(e)); }
  }, []);
  const saveAdd = useCallback(async () => {
    if (!adding?.file || idProduct === null) return setProblem("PHOTO_REQUIRED");
    setBusy(true); setProblem(null);
    try {
      await withTimeout(db.menu.addPhoto(idProduct, adding.file), UPLOAD_MS);
      toast(t("photo.added", { name: productName }));
      setAdding(null);
      await load();
    } catch (e) {
      const code = errorCode(e);
      setProblem(code);
      if (code === "MAX_IMAGES") void load();   // another device added one meanwhile: show the three there are
    } finally { setBusy(false); }
  }, [adding, idProduct, db, toast, t, productName, load]);

  const remove = useCallback(async () => {
    if (!viewing) return;
    setBusy(true); setProblem(null);
    try {
      await withTimeout(db.menu.removePhoto(viewing.photo.id));
      toast(t("photo.removed", { name: productName }));
      setViewing(null);
      await load();
    } catch (e) {
      const code = errorCode(e);
      setProblem(code);
      if (code === "NOT_FOUND") { setViewing(null); void load(); }   // removed on another device already
    } finally { setBusy(false); }
  }, [viewing, db, toast, t, productName, load]);

  return {
    photos, loadError, retry: () => void load(), full: (photos?.length ?? 0) >= 3,
    adding, openAdd, pickFile, saveAdd, closeAdd: () => { if (!busy) setAdding(null); },
    viewing, view: (photo: MenuPhoto, from: DOMRect | null) => { setProblem(null); setViewing({ photo, from }); },
    closeView: () => { if (!busy) setViewing(null); }, remove, busy, problem,
  };
}
export type PhotosState = ReturnType<typeof usePhotos>;
