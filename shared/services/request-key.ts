// shared/services/request-key.ts — a new random request key (REQUEST KEY RULE: "Try again" sends the same key, so an
// action whose reply was lost is never saved twice). A version-4 UUID made with crypto.getRandomValues, never
// crypto.randomUUID: browsers give randomUUID only on padlock (https) pages, and the shop PC's emergency page is plain http
// (CLAUDE.md section 2, Local address and HTTPS, step 5).
export function newRequestKey(): string {
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40;   // version 4
  b[8] = (b[8] & 0x3f) | 0x80;   // the RFC 4122 variant
  const h = [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}
