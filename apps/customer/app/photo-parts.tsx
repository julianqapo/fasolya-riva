"use client";
// apps/customer/app/photo-parts.tsx — a dish's photos (owner, 2026-12-07): Slides, the photos side by side that a finger
// (or a trackpad) slides through, snapping to each, with a small dot per photo centred at the bottom (only with two or
// more); and PhotoWindow, the big view in the shared Modal, opened by tapping a photo, which slides the same way, with
// Previous and Next for a mouse. Sliding is the browser's own smooth scroll, so it follows the finger and settles softly;
// the chosen dot grows smoothly (menu.module.css). Used by the menu (menu-parts.tsx). Props in, callbacks out.
import { useLayoutEffect, useRef, useState } from "react";
import { ChevronLeft, ChevronRight, Images } from "lucide-react";
import { Modal } from "@fasolya/ui/components/Modal";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import type { Language } from "@fasolya/ui/i18n";
import type { OrderState } from "./order.logic.ts";
import { money, word } from "./format.ts";
import type { T } from "./customer-shell.tsx";
import styles from "./menu.module.css";

/** The photos in a row that slides. `onOpen` (a card): each photo is a button that opens the big view on it; without it
 *  (the big view) the photos are plain pictures and the row itself takes the arrow keys. `big`: the big view's sizes and
 *  its Previous / Next. In Arabic the row runs right to left, so the browser counts its scroll from the right (negative). */
export function Slides({ t, urls, start = 0, name, onOpen, big }: { t: T; urls: string[]; start?: number; name: string;
  onOpen?: (i: number) => void; big?: boolean }) {
  const box = useRef<HTMLDivElement>(null);
  const [at, setAt] = useState(start);
  const reduce = useReduceMotion();
  const sign = () => (box.current && getComputedStyle(box.current).direction === "rtl" ? -1 : 1);
  // the big view opens on the photo that was tapped, already in place (no slide from the first one)
  useLayoutEffect(() => { const el = box.current; if (el && start) el.scrollTo({ left: sign() * start * el.clientWidth, behavior: "instant" }); }, []);   // eslint-disable-line react-hooks/exhaustive-deps
  const go = (i: number) => { const el = box.current; if (el) el.scrollTo({ left: sign() * i * el.clientWidth, behavior: reduce ? "auto" : "smooth" }); };
  const many = urls.length > 1;
  return (
    <div className={big ? styles.bigSlides : styles.slidesWrap}>
      <div ref={box} className={styles.slides} tabIndex={onOpen ? -1 : 0} aria-label={big ? t("photo.of", { name }) : undefined}
        onScroll={(e) => { const el = e.currentTarget; setAt(Math.round(Math.abs(el.scrollLeft) / el.clientWidth)); }}>
        {urls.map((u, i) => {
          // eslint-disable-next-line @next/next/no-img-element -- a photo already made small on upload (at most 1280px)
          const img = <img src={u} alt={big ? t("photo.n", { n: i + 1, count: urls.length, name }) : ""} draggable={false} />;
          return onOpen
            ? <button key={u} type="button" className={styles.slide} data-help="dish-photo" aria-label={t("photo.open", { name })} onClick={() => onOpen(i)}>{img}</button>
            : <div key={u} className={styles.slide}>{img}</div>;
        })}
      </div>
      {many && (
        <div className={styles.dotsRow}>
          {big && <button type="button" className={styles.nav} data-help="photo-nav" aria-label={t("photo.prev")} disabled={at === 0} onClick={() => go(at - 1)}><ChevronLeft aria-hidden className={styles.flip} /></button>}
          <span className={styles.dots} aria-hidden>{urls.map((u, i) => <i key={u} className={i === at ? styles.on : ""} />)}</span>
          {big && <button type="button" className={styles.nav} data-help="photo-nav" aria-label={t("photo.next")} disabled={at === urls.length - 1} onClick={() => go(at + 1)}><ChevronRight aria-hidden className={styles.flip} /></button>}
        </div>
      )}
    </div>
  );
}

/** The big view of a dish's photos (STRICT SCREEN RULES 16: in the shared window, which opens and closes with its own
 *  light): the dish's name and the place, the photos to slide, and in the footer its price with − and + (`amount`), so a
 *  customer who likes what they see adds it there. Keeps the closing dish's photos while the window shrinks away. */
export function PhotoWindow({ t, lang, o, amount }: { t: T; lang: Language; o: OrderState; amount: (id: number) => React.ReactNode }) {
  const last = useRef<{ id: number; index: number } | null>(null);
  if (o.viewer) last.current = o.viewer;
  const v = o.viewer ?? last.current;
  const d = v ? o.dishes.find((x) => x.id === v.id) : undefined;
  const p = o.place;
  if (!d || !p) return null;
  const name = word(d.name, lang);
  const urls = d.photos.map((x) => o.photos[x]).filter(Boolean);
  return (
    <Modal open={!!o.viewer} onClose={o.closePhotos} title={name} icon={Images} context={p.name} closeLabel={t("close")} wide
      footer={<div className={styles.bigFoot}><span className={styles.price}>{money(d.price, p.currency, lang)}</span>{amount(d.id)}</div>}>
      <Slides key={`${v!.id}:${v!.index}`} t={t} urls={urls} start={v!.index} name={name} big />
    </Modal>
  );
}
