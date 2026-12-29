// shared/services/customer.ts — every outside dependency of the customer app (apps/customer, go.fasolya.com) as one
// interface (CLAUDE.md section 5). The customer app talks only to the cloud: reads go straight to the database, every
// write goes through the customer cloud API (cloud/functions/customer-api, WHO LOGS A FAILED ACTION). The page logic
// knows only this file; apps/customer/services.container.ts gives it the Supabase one.
// Customers sign up and log in with Face ID or a fingerprint (a passkey, shown first), or with their email and a 6-digit
// code, never a password (EMAIL CODE LOGIN RULE, PASSKEY SIGN-UP RULE).
import type { PushService } from "./push.ts";

/** The customer's own account (get_my_profile): their name and email are readable only by them (CUSTOMER NAME READ RULE). */
export type Profile = {
  id: string;
  name: string;
  email: string;
  /** What other customers see at a restaurant (chat, wishes). Asked with the name at sign-up (0291); null only on an account
   *  kept from before, which the login page sends to the name step (profileComplete). */
  nickname: string | null;
  /** Their look (color_mode): light, dark, or "system" = Automatic, following the device. */
  colorMode: "light" | "dark" | "system";
  /** Their app language (customer.language, 0199), or null when never chosen: the device keeps its own. */
  language: "en" | "ar" | "syr" | "ku" | null;
  /** Their picture (CUSTOMER PHOTO RULE): Fasolya's illustration, their own photo (photoPath), or their initials. */
  photoChoice: "default" | "own" | "none";
  photoPath: string | null;
  /** Open to chat (CUSTOMER CHAT RULE point 0): off = in nobody's people list, nobody can ask them, they cannot ask. */
  enableChat: boolean;
};

/** Who is signed in on this device: their email ("" for an account made with Face ID that has none yet), and their account
 *  once they made it (null = signed in, but the name step is still to do). */
export type CustomerSession = { email: string; profile: Profile | null };

/** The account has a name and a nickname (PASSKEY SIGN-UP RULE point 3, 0291, owner 2026-12-12): until then the person is
 *  signed in but the name step is still to do, also on an account made before with Face ID, which asked nothing. Every page
 *  that needs an account asks this, never only `profile`, so closing the page never skips the step. */
export const profileComplete = (p: Profile | null | undefined): p is Profile =>
  !!p && /\S/.test(p.name ?? "") && /\S/.test(p.nickname ?? "");

/** One passkey on the account (Face ID or a fingerprint): where the phone keeps it ("iCloud Keychain", "Google Password
 *  Manager"…; null when the phone did not say), when it was added and last used. */
export type Passkey = { id: string; name: string | null; createdAt: string; lastUsedAt: string | null };

export interface CustomerAuth {
  /** The person signed in on this device, or null. Errors: OFFLINE, TIMEOUT (not known yet: never the same as signed out). */
  current(): Promise<CustomerSession | null>;
  /** Sends a 6-digit code; an email with no account gets one (sign-up and log-in are the same step). Errors:
   *  CODE_TOO_SOON, EMAIL_LIMIT, SIGNUPS_CLOSED, EMAIL_INVALID, OFFLINE, TIMEOUT. `language`: the screen's, so a new
   *  account's first code email comes in it (cloud/email-templates/README.md). */
  sendCode(email: string, language: NonNullable<Profile["language"]>): Promise<void>;
  /** Checks the code and signs in. Errors: WRONG_CODE, LOGIN_BLOCKED, OFFLINE, TIMEOUT. */
  verifyCode(email: string, code: string): Promise<CustomerSession>;
  /** The name step: makes the signed-in login's customer account (register_customer) with its name and nickname, both
   *  required, or gives them to an account kept from before with none (0291). Errors: NAME_REQUIRED, NICKNAME_REQUIRED,
   *  INVALID_VALUE, NO_PERMISSION, OFFLINE, TIMEOUT. */
  register(name: string, nickname: string): Promise<Profile>;
  /** This browser can make and use passkeys (an app's built-in browser or an old phone may not: then email only). */
  passkeySupported(): boolean;
  /** "Use Face ID or fingerprint", one tap (PASSKEY SIGN-UP RULE, owner 2026-12-12): signs in with this phone's passkey when
   *  this browser knows one (or, in the installed app, which keeps its own storage, when the phone has one); otherwise makes a
   *  new login with no email, kept only once the finger saved its passkey; a sign-in window that was closed goes on to the new
   *  login in the same tap. Ends signed in (the account itself is made at the name step, when profileComplete is false), or
   *  with nothing kept. Errors:
   *  PASSKEY_CANCELLED (both windows closed: a browser that remembered a passkey forgets it, so it is never stuck on an empty
   *  window), PASSKEY_NOT_FOUND (this browser then forgets it: the next tap makes a new account), PASSKEY_EXPIRED, PASSKEY_UNSUPPORTED, PASSKEY_UNAVAILABLE, PASSKEY_FAILED, PASSKEY_LIMIT, LOGIN_BLOCKED,
   *  SIGNUP_LIMIT, SIGNUP_UNAVAILABLE, OFFLINE, TIMEOUT. */
  continueWithPasskey(): Promise<CustomerSession>;
  /** A Face ID login found with no account (the page closed before its passkey was saved): removed at once, and this device
   *  signed out; a passkey saved after all keeps it. Never fails. */
  dropPasskeySignUp(): Promise<void>;
  /** The signed-in login has a passkey saved (a Face ID login whose page closed at the name step: it stays signed in and is
   *  asked again). Throws on network/auth errors (OFFLINE, TIMEOUT, LOGIN_AGAIN). */
  hasPasskey(): Promise<boolean>;
  /** This device only; never fails, also with no internet. */
  signOut(): Promise<void>;
  /** Called when the person signs in or out on this device. Returns the way to stop. */
  onChange(listener: (session: CustomerSession | null) => void): () => void;
}

/** How the customer signs in (Account → Sign-in): their passkeys, and an email added later with a code. */
export interface SignInService {
  /** Errors: OFFLINE, TIMEOUT. */
  passkeys(): Promise<Passkey[]>;
  /** "Add this phone". Errors: PASSKEY_CANCELLED, PASSKEY_ALREADY_ADDED, PASSKEY_LIMIT, PASSKEY_UNSUPPORTED,
   *  PASSKEY_UNAVAILABLE, PASSKEY_FAILED, OFFLINE, TIMEOUT. */
  addPasskey(): Promise<void>;
  /** Never the last way in (LAST_SIGN_IN: no email and one passkey). Errors: LAST_SIGN_IN, NOT_FOUND, OFFLINE, TIMEOUT. */
  removePasskey(id: string, hasEmail: boolean): Promise<void>;
  /** "Add email", step 1: a code to the new address, in the account's language, else the screen's (`language`). Errors:
   *  EMAIL_INVALID, EMAIL_TAKEN, CODE_TOO_SOON, EMAIL_LIMIT, OFFLINE, TIMEOUT. */
  sendEmailCode(email: string, language: NonNullable<Profile["language"]>): Promise<void>;
  /** "Add email", step 2: the code, then the email is saved on the account (set_my_customer_email). Errors: WRONG_CODE,
   *  LOGIN_BLOCKED, EMAIL_NOT_CHANGED, EMAIL_TAKEN, OFFLINE, TIMEOUT. */
  confirmEmailCode(email: string, code: string): Promise<Profile>;
}

/** The customer's own account settings. */
export interface ProfileService {
  /** Name, nickname, theme and light/dark (update_my_profile). Errors: INVALID_VALUE, NOT_FOUND, OFFLINE, TIMEOUT. */
  update(p: { name: string; nickname: string | null; colorMode: Profile["colorMode"] }): Promise<void>;
  /** Their app language (set_my_customer_language), also kept on their login for the code emails. Errors: INVALID_VALUE, NOT_FOUND, OFFLINE, TIMEOUT. */
  setLanguage(language: NonNullable<Profile["language"]>): Promise<void>;
}

/** One place in the directory (search_businesses): pinned first, then nearest ("near me") or by name. */
export type Place = {
  id: number; slug: string; name: string; type: string;
  /** false: paid time ran out, "not taking orders right now" (SUBSCRIPTION RULE) */
  takesOrders: boolean;
  pinned: boolean;
  /** km, only with "near me" */
  distanceKm: number | null;
  /** the city's name in each language, when the owner set the place's location */
  city: Record<"en" | "ar" | "syr" | "ku", string> | null;
};

export type PlaceSearch = { text: string; type: string; near: { latitude: number; longitude: number } | null; offset: number };

export interface PlacesService {
  /** 30 a page. Errors: INVALID_VALUE, NOT_FOUND, OFFLINE, TIMEOUT. */
  search(q: PlaceSearch): Promise<{ results: Place[]; hasMore: boolean }>;
  /** Pins or unpins a place (add_favourite_business / remove_favourite_business). */
  pin(idBusiness: number, on: boolean): Promise<void>;
}

/** The money unit a place's prices are in: its base currency (CURRENCY RULE). */
export type Currency = { code: string; symbol: string };
type Words = Record<"en" | "ar" | "syr" | "ku", string>;

/** One place, opened by its link (get_business). `inSearch`: its owner lets search engines show it (SEARCH LISTING RULE). */
export type PlaceInfo = { id: number; slug: string; name: string; type: string; isClosed: boolean; takesOrders: boolean;
  city: Words | null; currency: Currency; inSearch: boolean };
/** One place in the sitemap (list_search_listings): its link name and when its owner listed it. */
export type SearchListing = { slug: string; updatedAt: string };

/** One dish (get_menu): its section, name and line under it in each language, price (a plain number, MONEY IS A NUMBER RULE), photos. */
export type Dish = { id: number; idSection: number; section: Words; name: Words; description: Partial<Words> | null;
  price: number; available: boolean; photos: string[] };

/** Where the customer sits now (get_my_seat), at any place. */
export type Seat = { idBusiness: number; slug: string; name: string; type: string; place: string | null; since: string };

export type OrderType = "on_site" | "takeaway" | "delivery";
export type CheckoutLine = { idProduct: number; quantity: number; note?: string };

export interface PlacePageService {
  /** null when no place has this link. Errors: NO_PERMISSION, OFFLINE, TIMEOUT. */
  get(slug: string): Promise<PlaceInfo | null>;
  /** Errors: NOT_FOUND, BUSINESS_CLOSED, OFFLINE, TIMEOUT. */
  menu(idBusiness: number): Promise<Dish[]>;
  /** Where the customer sits now, or null. */
  seat(): Promise<Seat | null>;
  /** The addresses of dish photos, path → address: public, for anyone, and they never end (the 'products' bucket is public to
   *  read, 0224). A dish with no photo shows its letter tile. */
  photos(paths: string[]): Promise<Record<string, string>>;
  /** Sends the order; the place approves it (checkout_order). The same key on a retry saves it once (REQUEST KEY RULE).
   *  Errors: NOT_SEATED, PRODUCT_UNAVAILABLE, PRICE_MISSING, BUSINESS_CLOSED, NOT_FOUND, INVALID_VALUE, TOO_MANY_ITEMS,
   *  TOO_MANY_ORDERS (3 takeaway or delivery orders of theirs already wait here, or 10 sent in 30 minutes: ORDER FLOOD RULE), QUANTITY_DECIMALS, OFFLINE, TIMEOUT. */
  checkout(key: string, idBusiness: number, lines: CheckoutLine[], type: OrderType, contact?: number | null, location?: number | null): Promise<string>;
}

/** A line of an order or a bill: the dish's name in each language, how many, the price of one. */
export type Line = { product: Words | null; quantity: number; price: number; note?: string | null };
/** An order sent from the app, still waiting for the place (one checkout = one group). */
export type WaitingOrder = { idBusiness: number; group: string; type: OrderType; lines: Line[]; status: "pending" | "approved" | "rejected" | "expired" | "cancelled";
  rejectedReason: string | null; isGiftWish: boolean; createdAt: string; ids: number[];
  /** A wish: someone gave it (waiting for staff or approved), and the giver's table, null when their bill has none (0152). */
  gifted: boolean; gifterTable: string | null };
/** An approved takeaway or delivery order, followed to the door (customer_order_tracking). group: the waiting order it was. */
export type TrackedOrder = { idBusiness: number; id: number; idReservation: number; group: string | null; type: OrderType;
  status: "preparing" | "done" | "shipping" | "delivered" | "picked_up" | "cancelled"; createdAt: string; total: number; lines: Line[] };
export type PlaceRef = { id: number; slug: string; name: string; currency: Currency };
export type MyOrders = { waiting: WaitingOrder[]; tracking: TrackedOrder[]; places: PlaceRef[] };
/** A closed bill the customer was on (History). myDebt: the debts put on this customer on it, myOwed: what of them is still
 *  owed (base currency); never another guest's (0312). */
export type Visit = { place: PlaceRef; idReservation: number; closedAt: string; type: OrderType; table: string | null; total: number; lines: Line[];
  myDebt: number; myOwed: number };
/** History's filters (0312): unpaid = a debt put on this customer still owed on it; days the bill closed, "YYYY-MM-DD". */
export type VisitFilter = { status: "all" | "paid" | "unpaid"; from: string | null; to: string | null };

export interface OrdersService {
  mine(): Promise<MyOrders>;
  /** Only while the place has not answered (cancel_pending_order). Errors: ORDER_NOT_PENDING, NOT_FOUND. */
  cancel(idBusiness: number, group: string): Promise<void>;
  /** Send a cancelled order back to waiting (restore_cancelled_order). Only the customer who cancelled. Errors: ORDER_NOT_PENDING,
   *  TOO_MANY_ORDERS (as checkout). */
  restore(idBusiness: number, group: string): Promise<void>;
  /** 20 a page, newest first (list_my_visits); without a filter, every visit. Errors: INVALID_VALUE. */
  visits(offset: number, filter?: VisitFilter): Promise<{ visits: Visit[]; hasMore: boolean }>;
}

export type Contact = { id: number; phone: string };
export type Address = { id: number; idCity: number | null; city: Words | null; street: string | null; unit: string | null };
export type City = { id: number; name: Words; province: Words };
/** payMethods: the ways the place takes payments online, so a confirmed debt can be paid from the app (0319); none: only at
 *  the place. */
export type Debt = { id: number; idBusiness: number; placeName: string; amount: number; stillOwed: number; currency: Currency;
  status: "pending" | "confirmed" | "denied"; createdAt: string; payMethods: PayMethod[] };

/** A debt a place asks the customer to confirm before it exists (DEBT CONFIRMED FIRST RULE, 0235): the bill stays open
 *  until they answer. */
export type DebtAsk = { id: number; idBusiness: number; placeName: string; slug: string; amount: number; currency: Currency; askedAt: string };

export interface AccountService {
  contacts(): Promise<Contact[]>;
  addContact(phone: string): Promise<void>;
  removeContact(id: number): Promise<void>;
  addresses(): Promise<Address[]>;
  /** The city list (CITY LIST RULE): a delivery address picks its city from it. */
  cities(text: string): Promise<City[]>;
  addAddress(idCity: number, street: string, unit: string): Promise<void>;
  removeAddress(id: number): Promise<void>;
  debts(): Promise<Debt[]>;
  answerDebt(d: Debt, confirm: boolean): Promise<void>;
  /** Pays a confirmed debt online (the payment-gateway cloud function, 0319): amount null pays all that is still owed; the
   *  answer is the provider's page, which sends the customer back to Account's Debts, where TableService.confirmOnline asks
   *  about it. Errors: DEBT_NOT_CONFIRMED, NOT_FOUND, PAYMENTS_OFF, PAYMENTS_PAUSED, GATEWAY_CURRENCY, NOTHING_TO_PAY,
   *  PAYMENT_WAITING, OVERPAY, NEGATIVE_VALUE, AMOUNT_DECIMALS, BUSINESS_CLOSED, SUBSCRIPTION_EXPIRED, GATEWAY_UNREACHABLE,
   *  PAYMENTS_UNAVAILABLE, and for the same tap again PAYMENT_STARTED, PAYMENT_TRY_FAILED, REQUEST_KEY_REUSED. */
  payDebt(d: Debt, amount: number | null, requestKey: string, language: string, method: PayMethod): Promise<{ redirectUrl: string }>;
  /** The debts places ask this customer to confirm, not answered yet (list_my_debt_requests). */
  debtRequests(): Promise<DebtAsk[]>;
  /** Confirms with the phone the place may call (one of the customer's own), or denies (answer_debt_request). The same answer
   *  again answers the same. Errors: PHONE_REQUIRED, DEBT_ALREADY_ANSWERED, DEBT_REQUEST_ENDED (taken back, or the bill
   *  closed), NOT_FOUND. */
  answerDebtRequest(d: DebtAsk, confirm: boolean, idContact: number | null): Promise<void>;
  blocks(): Promise<{ id: number; nickname: string }[]>;
  unblock(id: number): Promise<void>;
  /** Chat on or off (set_enable_chat); off also declines the requests waiting for them. Errors: INVALID_VALUE, OFFLINE, TIMEOUT. */
  setChat(on: boolean): Promise<void>;
  /** The picture: 'own' uploads the (already small WebP) file first. Errors: PHOTO_NOT_UPLOADED, INVALID_VALUE. */
  setPhoto(choice: Profile["photoChoice"], file?: Blob): Promise<{ photoChoice: Profile["photoChoice"]; photoPath: string | null }>;
  /** A short-lived link to the customer's own photo (the bucket is private). */
  photoUrl(path: string): Promise<string | null>;
  /** CUSTOMER ACCOUNT DELETION RULE. Errors: ORDER_ACTIVE (an approved delivery or takeaway not finished; one still waiting is cancelled). */
  deleteAccount(): Promise<void>;
}

/** The bill the seated customer joined (get_my_bill). */
/** joinToken: the bill's join code, for the QR a friend scans to join the same table (JOIN CODE RULE). */
/** The bill the customer sits at (get_my_bill). Each line says whether they ordered it from their own phone (mine; the same
 *  dish ordered by others is a line of its own), and myTotal adds those up with their share of the bill's discount (0293), for the Bill tab's "Only mine" (0292). */
export type MyBill = { idReservation: number; joinToken: string; table: string | null; since: string; askedAt: string | null; total: number; paid: number;
  myTotal: number; lines: { idProduct: number; quantity: number; price: number; mine: boolean }[];
  /** ONLINE PAYMENT GATEWAY RULE (0296, 0299): the place takes payments online (at least one provider switched on), and my own online
   *  payments on this bill, newest first. */
  payOnline: boolean; payMethods: PayMethod[]; online: OnlinePayment[];
  /** What Pay online charges now, worked out by the database as start_online_payment charges it (0339): pending, anyone's
   *  payments on their way to this bill; left, what Pay full charges; mine, what Pay mine charges. */
  payAmounts: { pending: number; left: number; mine: number } | null };
export type OnlinePayment = { id: number; amount: number; status: "pending" | "paid" | "failed" | "cancelled" | "refunded"; at: string };
/** The three ways to pay online (owner, 2026-12-13): all that is left, my own dishes, or an amount I type. */
export type PayChoice = "full" | "mine" | "custom";
/** The ways the place switched on (0299): the customer picks one when there is more than one. */
export type PayMethod = "zaincash" | "fastpay" | "qicard";
export type Wish = { id: number; nickname: string; idProduct: number; table: string | null };
export type Person = { idJoin: number; nickname: string; table: string | null };
export type Chat = { id: number; status: "requested" | "accepted" | "declined"; askedByMe: boolean; idJoin: number; nickname: string; table: string | null };
/** A chat message, opened on this phone (CHAT ENCRYPTION RULE). body null: locked for another phone of this account (another
 *  device, a cleared browser), so it cannot be read here. */
export type Message = { id: number; mine: boolean; body: string | null; at: string };
/** A chat is read 50 messages at a time, newest first; scrolling up reads the 50 before (owner, 2026-12-19). Why: the whole
 *  chat in one read stopped at the cloud's 1,000 rows, so a long chat never showed its newest messages. Example: Lana's
 *  "I'm outside" (customer_chat_message.id 1001) was saved, and neither phone showed it. */
export const CHAT_PAGE = 50;
/** One read of a chat as this phone sees it: up to 50 of its messages, oldest to newest; `more` when there are messages before
 *  the first one here (within what was asked); and the six pictures both people compare (null until both phones have a key). */
export type ChatView = { messages: Message[]; more: boolean; code: string[] | null };
/** What this phone holds of one chat: messages with none missing between the first and the last, and whether older ones wait. */
export type ChatPages = { messages: Message[]; older: boolean };
/** Puts one read into what the phone holds: the newest page (the first read), the page before the first message held
 *  (scrolled up), or the messages after the last one held (one arrived, or one was sent). When more than a page came after the
 *  last one (`more`: the phone was away a while), what it holds starts again from that page, so a gap never hides inside.
 *  The page reads one chat's pages one after another, so each read starts where the one before it ended. */
export function joinChatPage(had: ChatPages | undefined, page: ChatView, asked: "newest" | "older" | "newer"): ChatPages {
  if (!had || asked === "newest") return { messages: page.messages, older: page.more };
  if (asked === "older") return { messages: [...page.messages, ...had.messages], older: page.more };
  if (page.more) return { messages: page.messages, older: true };
  return { messages: [...had.messages, ...page.messages], older: had.older };
}

export interface TableService {
  /** Joins a bill by its QR code (go.fasolya.com/<slug>/join/<bill>/<code>). Errors: NOT_FOUND (closed or wrong code), BUSINESS_CLOSED. */
  join(idBusiness: number, idReservation: number, token: string): Promise<void>;
  bill(idBusiness: number): Promise<MyBill | null>;
  askForBill(idBusiness: number): Promise<void>;
  /** Starts paying online (the payment-gateway cloud function) with the way chosen: the database works out the amount; the
   *  answer is that provider's page to send the customer to. Errors: NOT_SEATED, BILL_CLOSED, PAYMENTS_OFF, PAYMENTS_PAUSED (the place is
   *  moving between the cloud and its shop PC), GATEWAY_CURRENCY, NOTHING_TO_PAY,
   *  PAYMENT_WAITING, OVERPAY, NEGATIVE_VALUE, AMOUNT_DECIMALS, SUBSCRIPTION_EXPIRED, GATEWAY_UNREACHABLE, PAYMENTS_UNAVAILABLE, and for
   *  the same tap again: PAYMENT_STARTED (it already reached the provider's page), PAYMENT_TRY_FAILED (it ended), REQUEST_KEY_REUSED
   *  (the key was used with another amount, choice or provider, 0314). */
  payOnline(idBusiness: number, choice: PayChoice, amount: number | null, requestKey: string, language: string, method: PayMethod): Promise<{ redirectUrl: string }>;
  /** Back from the provider's page: asks the provider about the try and records it; "paid", "failed" or still "pending"
   *  (overpaid: true when paid after the bill closed or the debt changed, so staff must return it). */
  confirmOnline(idBusiness: number, id: number): Promise<{ status: string; overpaid?: boolean }>;
  leave(idBusiness: number): Promise<void>;
  wishes(idBusiness: number): Promise<Wish[]>;
  makeWish(idBusiness: number, idProduct: number): Promise<void>;
  gift(idBusiness: number, idWish: number): Promise<void>;
  people(idBusiness: number): Promise<Person[]>;
  chats(idBusiness: number): Promise<Chat[]>;
  askToChat(idBusiness: number, idJoin: number): Promise<void>;
  answerChat(idBusiness: number, idChat: number, accept: boolean): Promise<void>;
  block(idBusiness: number, idJoin: number | null, idChat: number | null): Promise<void>;
  /** 50 of the chat's messages, opened on this phone (CHAT_PAGE), and its picture code: the newest, those before `before`, or
   *  the newest after `after` (a message id). Puts this phone's key on the chat first when it is not the one saved there
   *  (set_chat_key). Errors: NOT_FOUND, OFFLINE, TIMEOUT. */
  messages(idBusiness: number, idChat: number, from?: { before?: number; after?: number }): Promise<ChatView>;
  /** Locks the text on this phone, then sends it (send_chat_message). Errors: CHAT_KEY_MISSING (the other phone has no key
   *  yet), NOT_SEATED, NOT_FOUND, OFFLINE, TIMEOUT. */
  send(idBusiness: number, idChat: number, body: string): Promise<void>;
  /** Live: called on every new message or chat change at this place; returns the way to stop. */
  watch(idBusiness: number, onChange: () => void): () => void;
}

export type CustomerServices = { auth: CustomerAuth; signIn: SignInService; profile: ProfileService; places: PlacesService; place: PlacePageService;
  orders: OrdersService; account: AccountService; table: TableService;
  /** Notifications on this device for the signed-in customer (shared/services/push.ts; CLAUDE.md section 8). */
  push: PushService };
