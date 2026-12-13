// shared/services/chat-lock.ts — locking customer chats on the phone (CHAT ENCRYPTION RULE, sql/RULES.md; owner, 2026-12-13:
// "no one will be able to see their chat, only the sender and the receiver, not even me as the developer").
// Each phone makes its own key pair once per account (ECDH P-256, the browser's own Web Crypto, no library). The secret half
// never leaves the phone: it is kept in the browser's own key storage (IndexedDB) and cannot even be read back out by the app
// (extractable: false). The public half goes on the chat (set_chat_key). A message is locked with AES-GCM under a key both
// phones work out alone from their own secret half and the other's public half; the database, the restaurant and Fasolya only
// ever hold the locked text. The chat's id is bound into every message (AES-GCM's additional data), so a locked message
// cannot be moved to another chat.
// The code at the top of a chat (safetyCode): six pictures made from both public keys. Both phones show the same six only if
// nobody swapped a key on the way; the two people look at each other's screen, no scanning (owner, 2026-12-13).
// A chat is read only on the phone that holds its key (owner, 2026-12-13): another device or a cleared browser sees the older
// messages as "can't be read on this device" and continues with its own key from then on.

/** Where a phone keeps its secret key: the browser's IndexedDB; tests give one in memory. */
export type KeyStore = { get(name: string): Promise<CryptoKeyPair | null>; put(name: string, pair: CryptoKeyPair): Promise<void> };

const subtle = () => globalThis.crypto.subtle;
const CURVE = { name: "ECDH", namedCurve: "P-256" } as const;
const enc = new TextEncoder(), dec = new TextDecoder();

export const toB64 = (b: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(b instanceof Uint8Array ? b : new Uint8Array(b))));
export const fromB64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

/** This phone's key pair for this account, made the first time (the secret half can never be read back out). */
export async function myKeys(store: KeyStore, account: string): Promise<CryptoKeyPair> {
  const name = `chat:${account}`;
  const have = await store.get(name);
  if (have) return have;
  const pair = await subtle().generateKey(CURVE, false, ["deriveKey"]) as CryptoKeyPair;
  await store.put(name, pair);
  return pair;
}

/** The public half as the database keeps it: the raw P-256 point, base64 ("B" then 86 characters then "="). */
export async function publicText(pair: CryptoKeyPair): Promise<string> {
  return toB64(await subtle().exportKey("raw", pair.publicKey));
}

async function lockKey(mine: CryptoKeyPair, theirs: string): Promise<CryptoKey> {
  const peer = await subtle().importKey("raw", fromB64(theirs), CURVE, false, []);
  return subtle().deriveKey({ name: "ECDH", public: peer }, mine.privateKey, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
}

/** Locks a message for the other phone: what send_chat_message takes. */
export async function lock(mine: CryptoKeyPair, theirs: string, idChat: number, text: string): Promise<{ ciphertext: string; iv: string }> {
  const iv = globalThis.crypto.getRandomValues(new Uint8Array(12));
  const data = await subtle().encrypt({ name: "AES-GCM", iv, additionalData: enc.encode(`chat:${idChat}`) }, await lockKey(mine, theirs), enc.encode(text));
  return { ciphertext: toB64(data), iv: toB64(iv) };
}

/** Opens a message saved in the database. Null when this phone cannot: it holds neither of the two keys it was locked for
 *  (another device, a cleared browser), or the text was changed. */
export async function open(mine: CryptoKeyPair, myPublic: string, idChat: number,
  m: { ciphertext: string; iv: string; senderKey: string; receiverKey: string }): Promise<string | null> {
  const theirs = m.senderKey === myPublic ? m.receiverKey : m.receiverKey === myPublic ? m.senderKey : null;
  if (!theirs) return null;
  try {
    const data = await subtle().decrypt({ name: "AES-GCM", iv: fromB64(m.iv), additionalData: enc.encode(`chat:${idChat}`) },
      await lockKey(mine, theirs), fromB64(m.ciphertext));
    return dec.decode(data);
  } catch { return null; }
}

/** 64 pictures anyone can name aloud, the same on every phone. */
const PICTURES = [..."🍎🍌🍇🍉🍒🍋🥕🌽🍄🥑🍕🍔🌮🍩🍪🎂☕🍵🥛🍯🐶🐱🐭🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🐔🐧🐦🦆🦉🐢🐍🐙🦀🐟🐬🐳🦋🐝🐞🌵🌲🌻🌹🍁⭐🌙☀🌈⚡❄🔥💧🎈🔑"];

/** The six pictures both people compare: from both public keys, the same whichever phone works it out. */
export async function safetyCode(keyA: string, keyB: string): Promise<string[]> {
  const [a, b] = [keyA, keyB].sort();
  const h = new Uint8Array(await subtle().digest("SHA-256", enc.encode(`${a}|${b}`)));
  return Array.from({ length: 6 }, (_, i) => PICTURES[h[i] % 64]);
}

/** The browser's key storage (IndexedDB), opened once. A browser that refuses it (a private window on some phones) keeps
 *  the keys only while the page is open. */
export function browserKeyStore(): KeyStore {
  const memory = new Map<string, CryptoKeyPair>();
  const db = (): Promise<IDBDatabase | null> => new Promise((resolve) => {
    try {
      const r = indexedDB.open("fasolya-chat", 1);
      r.onupgradeneeded = () => r.result.createObjectStore("keys");
      r.onsuccess = () => resolve(r.result);
      r.onerror = () => resolve(null);
    } catch { resolve(null); }
  });
  return {
    async get(name) {
      if (memory.has(name)) return memory.get(name)!;
      const d = await db();
      if (!d) return null;
      return await new Promise((resolve) => {
        const q = d.transaction("keys").objectStore("keys").get(name);
        q.onsuccess = () => { const v = (q.result as CryptoKeyPair | undefined) ?? null; if (v) memory.set(name, v); resolve(v); };
        q.onerror = () => resolve(null);
      });
    },
    async put(name, pair) {
      memory.set(name, pair);
      const d = await db();
      if (!d) return;
      await new Promise<void>((resolve) => {
        const tx = d.transaction("keys", "readwrite");
        tx.objectStore("keys").put(pair, name);
        tx.oncomplete = () => resolve(); tx.onerror = () => resolve();
      });
    },
  };
}
