// shared/services/customer.ts — every outside dependency of the customer app (apps/customer, go.fasolya.com) as one
// interface (CLAUDE.md section 5). The customer app talks only to the cloud: reads go straight to the database, every
// write goes through the customer cloud API (cloud/functions/customer-api, WHO LOGS A FAILED ACTION). The page logic
// knows only this file; apps/customer/services.container.ts picks the Supabase or pretend implementation.
// Customers sign up and log in with their email and a 6-digit code, never a password (EMAIL CODE LOGIN RULE).

/** The customer's own account (get_my_profile): their name and email are readable only by them (CUSTOMER NAME READ RULE). */
export type Profile = {
  id: string;
  name: string;
  email: string;
  /** What other customers see at a restaurant (chat, wishes); none = not listed for chat (CUSTOMER CHAT RULE). */
  nickname: string | null;
  themeId: string | null;
  colorMode: "light" | "dark" | "system";
};

/** Who is signed in on this device: their email, and their account once they made it (null = signed in, but the name
 *  step is still to do). */
export type CustomerSession = { email: string; profile: Profile | null };

export interface CustomerAuth {
  /** The person signed in on this device, or null. */
  current(): Promise<CustomerSession | null>;
  /** Sends a 6-digit code; an email with no account gets one (sign-up and log-in are the same step). Errors:
   *  CODE_TOO_SOON, EMAIL_LIMIT, SIGNUPS_CLOSED, INVALID_VALUE, OFFLINE, TIMEOUT. */
  sendCode(email: string): Promise<void>;
  /** Checks the code and signs in. Errors: WRONG_CODE, LOGIN_BLOCKED, OFFLINE, TIMEOUT. */
  verifyCode(email: string, code: string): Promise<CustomerSession>;
  /** Makes the signed-in email's customer account (register_customer). Errors: INVALID_VALUE, NO_PERMISSION, OFFLINE, TIMEOUT. */
  register(name: string, nickname: string): Promise<Profile>;
  signOut(): Promise<void>;
  /** Called when the person signs in or out on this device. Returns the way to stop. */
  onChange(listener: (session: CustomerSession | null) => void): () => void;
}

/** The customer's own account settings. */
export interface ProfileService {
  /** Name, nickname, theme and light/dark (update_my_profile). Errors: INVALID_VALUE, NOT_FOUND, OFFLINE, TIMEOUT. */
  update(p: { name: string; nickname: string | null; themeId: string | null; colorMode: Profile["colorMode"] }): Promise<void>;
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

export type CustomerServices = { auth: CustomerAuth; profile: ProfileService; places: PlacesService };
