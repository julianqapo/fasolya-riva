// shared/services/mock/shop-pc.ts — a pretend shop PC and its owner's card, so the Shop PC card and the setup page are
// tested with no cloud (CLAUDE.md section 5). It answers like the real ones: a wrong password asks nothing (WRONG_LOGIN);
// the PC waits until the owner approves exactly it (SERVER_NOT_PENDING otherwise); approving and switching need the
// owner's fresh email login (REAUTH_NEEDED); switching needs the owner's POS login and an approved PC (INVALID_VALUE);
// moving back to the cloud needs a business on the shop PC (INVALID_VALUE).
import { DbError } from "../errors.ts";
import type { SetupStatus, ShopPcDb, ShopPcStatus } from "../shop-pc.ts";

export function mockShopPc({ delayMs = 200, fresh = true, password = "Right#2026", hybrid = false, switchedOff = null }:
  { delayMs?: number; fresh?: boolean; password?: string; hybrid?: boolean; switchedOff?: number | null } = {}): ShopPcDb {
  const card: ShopPcStatus = { syncType: hybrid ? "hybrid" : "cloud", switchRequestedTo: null, hasServer: hybrid, approvedAt: hybrid ? new Date() : null, ownerPosLogin: true, pending: null,
    copy: null, move: null, posResetAt: null, photos: null, unsent: null, lastSyncedAt: null, pcSeenAt: null, syncProblem: null };
  // switchedOff: a PC switched off with that many changes never sent (TRYING HYBRID AGAIN)
  let pc: SetupStatus = switchedOff === null
    ? { stage: "unpaired", slug: null, askedBy: null, askedAt: null, progress: null, problem: null, move: null, startAgain: null, emergency: null, photos: null }
    : { stage: "replaced", slug: "riva", askedBy: null, askedAt: null, progress: null, problem: null, move: null, startAgain: { unsent: switchedOff }, emergency: null, photos: null };
  const PC_ID = "cccccccc-0000-4000-8000-000000000001";
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const reauth = () => { if (!fresh) throw new DbError("REAUTH_NEEDED"); };
  return {
    status: () => wait(() => ({ ...card, pending: card.pending && { ...card.pending } })),
    approve: (id) => wait(() => {
      reauth();
      if (!card.pending || card.pending.id !== id) throw new DbError("SERVER_NOT_PENDING");
      Object.assign(card, { hasServer: true, approvedAt: new Date(), pending: null });
      pc = { ...pc, stage: "approved" };
    }),
    reject: () => wait(() => {
      if (!card.pending) throw new DbError("SERVER_NOT_PENDING");
      card.pending = null;
      pc = { ...pc, stage: "request_gone" };
    }),
    switchToShopPc: () => wait(() => {
      reauth();
      if (!card.ownerPosLogin || !card.hasServer || card.syncType === "hybrid") throw new DbError("INVALID_VALUE");
      card.switchRequestedTo = "hybrid";
      card.copy = { rows: 0, toCopy: 3000 };
      pc = { ...pc, stage: "preparing", progress: { tablesDone: 0, tables: 38, rows: 0, total: 3000 } };
    }),
    moveToCloud: () => wait(() => {
      reauth();
      if (card.syncType !== "hybrid" || card.switchRequestedTo) throw new DbError("INVALID_VALUE");
      card.switchRequestedTo = "cloud";
      card.move = { sent: 0, toSend: 40 };
      pc = { ...pc, move: { stage: "moving", sent: 0, total: 40 } };
    }),
    unsentChanges: () => wait(() => {
      if (pc.stage !== "replaced") throw new DbError("INVALID_VALUE");
      return { total: 1, cards: [{ bill: null, entries: [{ id: 1, table: "expenditure", recordId: 1, action: "insert", details: { amount: 10000 },
        who: { id: 2, name: "sara", isOwner: false }, at: new Date(), product: null, currency: { code: "IQD", decimals: 0 } }] }] };
    }),
    setupStatus: () => wait(() => ({ ...pc })),
    ask: (slug, username, typed) => wait(() => {
      if (pc.stage !== "unpaired") throw new DbError("ALREADY_PAIRED");
      if (typed !== password) throw new DbError("WRONG_LOGIN");
      pc = { ...pc, stage: "waiting", slug: slug.trim().toLowerCase(), askedBy: username.trim().toLowerCase(), askedAt: new Date() };
      card.pending = { id: PC_ID, requestedBy: pc.askedBy, requestedAt: pc.askedAt! };
      return { ...pc };
    }),
    pcVersion: async () => null,
    updateNow: async () => { throw new DbError("CLOUD_ONLY"); },
    startAgain: (username, typed, confirm) => wait(() => {
      if (!pc.startAgain) throw new DbError("INVALID_VALUE");
      if (typed !== password) throw new DbError("WRONG_LOGIN");
      if (username.trim().toLowerCase() !== "owner") throw new DbError("OWNER_ONLY");
      if ((pc.startAgain.unsent ?? 0) > 0 && !confirm) throw new DbError("UNSENT_CHANGES");
      pc = { stage: "waiting", slug: pc.slug, askedBy: "owner", askedAt: new Date(), progress: null, problem: null, move: null, startAgain: null, emergency: null, photos: null };
      return { ...pc };
    }),
    startOver: () => wait(() => {
      if (pc.stage !== "request_gone") throw new DbError("ALREADY_PAIRED");
      pc = { stage: "unpaired", slug: null, askedBy: null, askedAt: null, progress: null, problem: null, move: null, startAgain: null, emergency: null, photos: null };
      return { ...pc };
    }),
  };
}
