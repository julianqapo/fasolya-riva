// apps/staff/app/(restaurant)/bookings/bookings.view.phone.tsx — Bookings on a phone, as designed in
// parked/apple-design/studio.html: Today / Tomorrow / Later and + Booking under the large title; the bookings as one list with
// its sort and the legend; a tap slides the booking in as its own screen with Back; every change opens as a sheet.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { bookingsHelp } from "./bookings.help.ts";
import { AddBooking, BookingDetail, BookingList, BookingWindows, DayStrip, Legend } from "./bookings.sections.tsx";
import type { ViewProps } from "./bookings.view.shared.ts";
import styles from "./bookings.module.css";

export function BookingsPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.picked !== null && s.rows.some((b) => b.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/bookings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={bookingsHelp} t={t} rtl={rtl} />} band={level === 0 ? <DayStrip t={t} s={s} /> : undefined}
      phoneActions={level === 0 ? <AddBooking t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, as the Floor's */}
      {/* a new key slides the next level in from the reading end: the list, or the booking picked */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <><div className={`${styles.listArea} ${styles.phoneArea}`}><BookingList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
            <Legend t={t} language={language} s={s} /></>
          : <BookingDetail {...p} back={{ rtl }} />}
      </m.div>
      <BookingWindows {...p} />
    </StaffShell>
  );
}
