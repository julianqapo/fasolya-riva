// apps/staff/app/(restaurant)/bookings/bookings.view.tablet.tsx — Bookings on a tablet, as designed in
// parked/apple-design/studio.html: Today / Tomorrow / Later and + Booking at the end of the top bar; the day's bookings as one list with its sort,
// 50 at a time, with the legend under it; the booking picked in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { bookingsHelp } from "./bookings.help.ts";
import { AddBooking, BookingDetail, BookingList, BookingWindows, DayStrip, Legend } from "./bookings.sections.tsx";
import type { ViewProps } from "./bookings.view.shared.ts";
import styles from "./bookings.module.css";

export function BookingsTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/bookings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={bookingsHelp} t={t} rtl={rtl} />} bandEnd band={<span className={styles.tools}><DayStrip t={t} s={s} /><AddBooking t={t} s={s} touch /></span>}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><BookingList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <BookingDetail {...p} />
      </div>
      <BookingWindows {...p} />
    </StaffShell>
  );
}
