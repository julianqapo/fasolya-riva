"use client";
// apps/customer/app/frame.tsx — the frame's buttons before the "?" on every page: scan a table's QR code, and the bell
// with what waits for the customer (CLAUDE.md section 8, The bell). Built in their own steps (scan.tsx, bell.tsx).
import type { T } from "./customer-shell.tsx";

export function Frame(_: { t: T }) {
  return null;
}
