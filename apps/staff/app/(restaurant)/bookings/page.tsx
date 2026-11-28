"use client";
// apps/staff/app/(restaurant)/bookings/page.tsx — Bookings: tables booked for later and their deposits (sql: booking, place,
// reservation; list_bookings, create_booking, update_booking, cancel_booking, mark_booking_arrived, open_booking_bill,
// record_payment). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useBookings } from "./bookings.logic.ts";
import { BookingsDesktop } from "./bookings.view.desktop.tsx";
import { BookingsTablet } from "./bookings.view.tablet.tsx";
import { BookingsPhone } from "./bookings.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function BookingsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useBookings(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <BookingsPhone {...props} /> : layout === "tablet" ? <BookingsTablet {...props} /> : <BookingsDesktop {...props} />;
}
