"use client";
// shared/ui/components/PhotoEditor.tsx — the photo editor, inside a window once a photo is picked (owner, 2026-12-13): the
// photo in a square (drag to move it, pinch, scroll or slide to zoom), turn left or right, mirror, start over, and a look
// (Original, Warm, …) or the light, contrast and colour sliders. Used by the staff Menu page's Add photo and the customer's
// profile photo (Account), so both look and work the same (STRICT SCREEN RULES 28). The maths is ../photo-edit.ts, the same
// matrix the saved photo is drawn with, so what is shown is what is saved. Its words are the shared ones (photo_edit.*);
// its buttons carry photo-turn, photo-look and photo-choose, which each page using it lists in its help (help-check.test.ts:
// partIds). Props in, callbacks out; no data access.
import { useLayoutEffect, useRef, useState, type HTMLAttributes, type KeyboardEvent, type PointerEvent, type ReactNode } from "react";
import { Contrast, Droplet, FlipHorizontal2, ImagePlus, RotateCcw, RotateCw, Sun, Undo2, ZoomIn } from "lucide-react";
import { Button } from "./Button.tsx";
import { Choice } from "./Choice.tsx";
import { Icon } from "./Icon.tsx";
import { SmoothHeight } from "./Reveal.tsx";
import { useT } from "../language.tsx";
import { LOOKS, MAX_ZOOM, NO_EDIT, canFilter, filterOf, flip, matrix, pan, turn, type Look, type PhotoEdit } from "../photo-edit.ts";
import styles from "./PhotoEditor.module.css";

type Edit = (change: (e: PhotoEdit, w: number, h: number) => PhotoEdit) => void;
type Props = { src: string; w: number; h: number; edit: PhotoEdit; onEdit: Edit; onPick: (f: File | null) => void; touch: boolean };

/** The photo as it will be saved, drawn in a square that measures itself (the matrix needs its size in pixels). */
function Shown({ src, w, h, edit, className, children, ...rest }: { src: string; w: number; h: number; edit: PhotoEdit; className: string;
  children?: ReactNode } & HTMLAttributes<HTMLDivElement>) {
  const ref = useRef<HTMLDivElement>(null);
  const [view, setView] = useState(0);
  useLayoutEffect(() => {
    const el = ref.current; if (!el) return;
    const ro = new ResizeObserver(() => setView(el.clientWidth));
    ro.observe(el); setView(el.clientWidth);
    return () => ro.disconnect();
  }, []);
  return (
    // ltr: the matrix is in screen pixels from the top left, in every language; the photo rests where its matrix puts it
    // (data-rests-moved: the screen sweep does not take it for a part still sliding in)
    <div ref={ref} dir="ltr" className={className} data-view={view} {...rest}>
      {view > 0 && <img src={src} alt="" draggable={false} className={styles.edImg} data-rests-moved
        style={{ inlineSize: w, blockSize: h, transform: `matrix(${matrix(w, h, edit, view).join(",")})`, filter: filterOf(edit) }} />}
      {children}
    </div>
  );
}

export function PhotoEditor({ src, w, h, edit, onEdit, onPick, touch }: Props) {
  const t = useT();
  // the looks and sliders only where the canvas can save them (Safari before 18 cannot: photo-edit.ts canFilter)
  const [filters] = useState(canFilter);
  const [tab, setTab] = useState<"looks" | "adjust">("looks");
  // the fingers on the photo: one drags it, two pinch it
  const fingers = useRef(new Map<number, { x: number; y: number }>());
  const spread = useRef(0);
  const gap = () => { const [a, b] = [...fingers.current.values()]; return Math.hypot(a.x - b.x, a.y - b.y); };
  const zoomBy = (k: number) => onEdit((e) => ({ ...e, zoom: e.zoom * k }));

  const down = (e: PointerEvent<HTMLDivElement>) => {
    try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* a pointer already gone: the drag still works inside the square */ }
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    spread.current = fingers.current.size === 2 ? gap() : 0;
  };
  const move = (e: PointerEvent<HTMLDivElement>) => {
    const was = fingers.current.get(e.pointerId); if (!was) return;
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const view = e.currentTarget.clientWidth;
    if (fingers.current.size === 1) onEdit((ed, pw, ph) => pan(pw, ph, ed, e.clientX - was.x, e.clientY - was.y, view));
    else if (fingers.current.size === 2) { const d = gap(); if (spread.current) zoomBy(d / spread.current); spread.current = d; }
  };
  const up = (e: PointerEvent<HTMLDivElement>) => {
    fingers.current.delete(e.pointerId);
    spread.current = fingers.current.size === 2 ? gap() : 0;
  };
  // the keyboard: arrows move the photo, + and - zoom
  const key = (e: KeyboardEvent<HTMLDivElement>) => {
    const step = ({ Left: [10, 0], Right: [-10, 0], Up: [0, 10], Down: [0, -10] } as Record<string, [number, number]>)[e.key.replace(/^Arrow/, "")];
    const view = e.currentTarget.clientWidth;
    if (e.key.startsWith("Arrow") && step) { e.preventDefault(); onEdit((ed, pw, ph) => pan(pw, ph, ed, step[0], step[1], view)); }
    else if (e.key === "+" || e.key === "=") zoomBy(1.1);
    else if (e.key === "-") zoomBy(1 / 1.1);
  };

  const slider = (field: "light" | "contrast" | "color", icon: typeof Sun) => (
    <label className={styles.edSlider}>
      <Icon icon={icon} size={16} /><span>{t(`photo_edit.${field}`)}</span>
      <input type="range" min={0.5} max={1.5} step={0.05} value={edit[field]}
        onChange={(e) => { const v = Number(e.target.value); onEdit((ed) => ({ ...ed, [field]: v })); }} />
    </label>
  );

  return (
    <div className={styles.editorBox}><div className={styles.editor}>
      <div className={styles.edStage}>
        <Shown src={src} w={w} h={h} edit={edit} className={styles.edCrop} role="img" aria-label={t("photo_edit.square")} tabIndex={0}
          onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onKeyDown={key}
          onWheel={(e) => zoomBy(Math.exp(-e.deltaY / 400))}>
          <span className={styles.edGrid} aria-hidden />
        </Shown>
        <p className={styles.hint}>{t("photo_edit.edit_hint")}</p>
      </div>
      <div className={styles.edControls}>
        <div className={styles.edTools}>
          <Button touch={touch} data-help="photo-turn" aria-label={t("photo_edit.turn_left")} title={t("photo_edit.turn_left")}
            onClick={() => onEdit((e, pw, ph) => turn(pw, ph, e, -1))}><Icon icon={RotateCcw} /></Button>
          <Button touch={touch} data-help="photo-turn" aria-label={t("photo_edit.turn_right")} title={t("photo_edit.turn_right")}
            onClick={() => onEdit((e, pw, ph) => turn(pw, ph, e, 1))}><Icon icon={RotateCw} /></Button>
          <Button touch={touch} data-help="photo-turn" aria-label={t("photo_edit.flip")} title={t("photo_edit.flip")}
            onClick={() => onEdit((e, pw, ph) => flip(pw, ph, e))}><Icon icon={FlipHorizontal2} /></Button>
          <Button touch={touch} data-help="obvious" aria-label={t("photo_edit.reset")} title={t("photo_edit.reset")}
            onClick={() => onEdit(() => NO_EDIT)}><Icon icon={Undo2} flip /></Button>
          <label className={`${styles.edOther} ${touch ? styles.edOtherTouch : ""}`}>
            <Icon icon={ImagePlus} size={16} /><span>{t("photo_edit.other")}</span>
            <input type="file" accept="image/*" data-help="photo-choose" aria-label={t("photo_edit.other")}
              onChange={(e) => { onPick(e.target.files?.[0] ?? null); e.target.value = ""; }} />
          </label>
        </div>
        <label className={styles.edSlider}>
          <Icon icon={ZoomIn} size={16} /><span>{t("photo_edit.zoom")}</span>
          <input type="range" min={1} max={MAX_ZOOM} step={0.01} value={edit.zoom}
            onChange={(e) => { const v = Number(e.target.value); onEdit((ed) => ({ ...ed, zoom: v })); }} />
        </label>
        {filters && <>
          <Choice segmented fill touch={touch} hideLabel label={t("photo_edit.tabs")} value={tab} onPick={setTab} data-help="photo-look"
            options={[{ id: "looks", label: t("photo_edit.tab.looks") }, { id: "adjust", label: t("photo_edit.tab.adjust") }]} />
          <SmoothHeight>
            {tab === "looks"
              ? <div className={styles.edLooks} role="radiogroup" aria-label={t("photo_edit.tab.looks")}>
                  {(Object.keys(LOOKS) as Look[]).map((look) => (
                    <button key={look} type="button" role="radio" aria-checked={edit.look === look} data-help="photo-look"
                      className={`${styles.edLook} ${edit.look === look ? styles.edLookOn : ""}`}
                      onClick={() => onEdit((e) => ({ ...e, look }))}>
                      <Shown src={src} w={w} h={h} edit={{ ...edit, look, light: 1, contrast: 1, color: 1 }} className={styles.edThumb} />
                      <span>{t(`photo_edit.look.${look}`)}</span>
                    </button>
                  ))}
                </div>
              : <div className={styles.edSliders}>
                  {slider("light", Sun)}{slider("contrast", Contrast)}{slider("color", Droplet)}
                </div>}
          </SmoothHeight>
        </>}
      </div>
    </div></div>
  );
}
