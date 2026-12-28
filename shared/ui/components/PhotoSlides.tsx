"use client";
// shared/ui/components/PhotoSlides.tsx — a dish's photos (owner, 2026-12-07; shared 2026-12-13): the photos side by side
// that a finger (or a trackpad) slides through, snapping to each, with a small dot per photo centred at the bottom (only
// with two or more). Its `big` form is a window's big view, with Previous and Next for a mouse and the arrow keys. Sliding
// is the browser's own smooth scroll, so it follows the finger and settles softly; the chosen dot grows smoothly. Used by
// the customer app's menu (menu-parts.tsx) and the staff Bill's dish cards and photo window. Props in, callbacks out; its
// words are the shared `photos.*` (shared/ui/i18n). Its photo buttons carry `dish-photo`: every page using it lists it.
import { useLayoutEffect, useRef, useState } from "react";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { useReduceMotion } from "../reduce-motion.tsx";
import { useT } from "../language.tsx";
import styles from "./PhotoSlides.module.css";

type Props = { urls: string[]; start?: number; name: string; onOpen?: (i: number) => void; big?: boolean; touch?: boolean };

/** The photos in a row that slides. `onOpen` (a card): each photo is a button that opens the big view on it; without it
 *  (the big view) the photos are plain pictures and the row itself takes the arrow keys. `big`: the big view's sizes and
 *  its Previous / Next. In Arabic the row runs right to left, so the browser counts its scroll from the right (negative). */
export function PhotoSlides({ urls, start = 0, name, onOpen, big, touch }: Props) {
  const t = useT();
  const box = useRef<HTMLDivElement>(null);
  const [at, setAt] = useState(start);
  const reduce = useReduceMotion();
  const sign = () => (box.current && getComputedStyle(box.current).direction === "rtl" ? -1 : 1);
  // the big view opens on the photo that was tapped, already in place (no slide from the first one)
  useLayoutEffect(() => { const el = box.current; if (el && start) el.scrollTo({ left: sign() * start * el.clientWidth, behavior: "instant" }); }, []);   // eslint-disable-line react-hooks/exhaustive-deps
  const go = (i: number) => { const el = box.current; if (el) el.scrollTo({ left: sign() * i * el.clientWidth, behavior: reduce ? "auto" : "smooth" }); };
  const many = urls.length > 1;
  return (
    <div className={`${big ? styles.bigSlides : styles.slidesWrap} ${touch ? styles.touch : ""}`}>
      <div ref={box} className={styles.slides} tabIndex={onOpen ? -1 : 0} aria-label={big ? t("photos.of", { name }) : undefined}
        onScroll={(e) => { const el = e.currentTarget; setAt(Math.round(Math.abs(el.scrollLeft) / el.clientWidth)); }}>
        {urls.map((u, i) => {
          // eslint-disable-next-line @next/next/no-img-element -- a photo already made small on upload (at most 1280px)
          const img = <img src={u} alt={big ? t("photos.n", { n: i + 1, count: urls.length, name }) : ""} draggable={false} loading={big ? undefined : "lazy"} />;
          return onOpen
            ? <button key={u} type="button" className={styles.slide} data-help="dish-photo" aria-label={t("photos.open", { name })} onClick={() => onOpen(i)}>{img}</button>
            : <div key={u} className={styles.slide}>{img}</div>;
        })}
      </div>
      {many && (
        <div className={styles.dotsRow}>
          {big && <button type="button" className={styles.nav} data-help="obvious" aria-label={t("photos.prev")} disabled={at === 0} onClick={() => go(at - 1)}><Icon icon={ChevronLeft} size={18} flip /></button>}
          <span className={styles.dots} aria-hidden>{urls.map((u, i) => <i key={u} className={i === at ? styles.on : ""} />)}</span>
          {big && <button type="button" className={styles.nav} data-help="obvious" aria-label={t("photos.next")} disabled={at === urls.length - 1} onClick={() => go(at + 1)}><Icon icon={ChevronRight} size={18} flip /></button>}
        </div>
      )}
    </div>
  );
}
