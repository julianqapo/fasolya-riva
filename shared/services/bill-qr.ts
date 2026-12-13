// shared/services/bill-qr.ts — the text in the QR code a customer shows for one closed bill in their History (customer app), read
// by the staff Reservation History's Scan, which then lists only that bill (list_bill_history p_id_reservation, 0311). Owner,
// 2026-12-13. "fasolya:bill:<organization_slug>:<bill number>": the slug, because bill numbers repeat across businesses (each
// counts from 1), so Riva's cashier scanning Adam Grill's bill 412 is told it is another place's, never shown Riva's own 412.
// Nothing secret in it: a staff member who may open the page may read every bill of their business anyway.

export const billQrText = (slug: string, bill: number) => `fasolya:bill:${slug}:${bill}`;

/** The place and the bill a scanned text names, or null when it is not a bill's QR code (a table's join link, a website). */
export function billFromQr(text: string): { slug: string; bill: number } | null {
  const m = /^fasolya:bill:([a-z0-9-]{3,40}):([1-9][0-9]{0,14})$/.exec(text.trim());
  return m ? { slug: m[1], bill: Number(m[2]) } : null;
}
