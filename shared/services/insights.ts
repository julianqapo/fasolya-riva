// shared/services/insights.ts — what the Insights page needs from the database (0355, ADVANCED REPORTS RULE): the stock
// forecast (insight_forecast), the shopping list (insight_shopping_list), the waste of a period (insight_waste), the profit of each item (insight_profit), the busy
// hours (insight_busy_hours) and where to buy each product (insight_suppliers). Every number is counted, sorted and paged by
// the database (TABLE READ RULE); the page only shows it. Reads only. The page knows only this interface.
import type { Unit } from "./menu.ts";
import type { LocalText } from "./text.ts";

/** How sure a forecast is: 'good' with a year of history, 'rough' with less, 'none' with under 7 days. */
export type Confidence = "good" | "rough" | "none";
export type Occasion = { name: string; starts: string; ends: string };
export type ForecastRow = {
  id: number; name: LocalText; unit: Unit; left: number; daily: number | null; week: number | null; month: number | null;
  buyWeek: number | null; buyMonth: number | null; daysLeft: number | null; expiring: number | null; nextExpiry: string | null;
  confidence: Confidence;
};
export type ForecastSort = "name" | "left" | "week" | "month" | "buy_week" | "buy_month" | "days_left" | "expiring";
export type ForecastPage = { rows: ForecastRow[]; total: number; today: string; occasions: Occasion[]; counts: Record<Confidence, number> };

export type WasteRow = { id: number; name: LocalText; unit: Unit; damaged: number; expired: number; quantity: number; cost: number };
export type WasteSort = "name" | "damaged" | "expired" | "quantity" | "cost";
export type WastePage = { rows: WasteRow[]; total: number; cost: number; damagedCost: number; expiredCost: number };

export type ProfitRow = { id: number; name: LocalText; unit: Unit; quantity: number; sales: number; cost: number; profit: number; margin: number | null };
export type ProfitSort = "name" | "quantity" | "sales" | "profit" | "margin";
export type ProfitPage = { rows: ProfitRow[]; total: number; sales: number; cost: number; profit: number };

/** weekday 1 = Monday … 7 = Sunday, in the business's own time zone; weekdays: how many of each the period held. */
export type BusyCell = { weekday: number; hour: number; bills: number; sales: number };
export type BusyHours = { cells: BusyCell[]; weekdays: Record<number, number>; bills: number; sales: number };

export type SupplierPrice = { idSupplier: number; supplier: string; price: number; at: string };
export type PriceRise = SupplierPrice & { before: number; percent: number };
export type SupplierRow = {
  id: number; name: LocalText; unit: Unit; last: SupplierPrice | null; cheapest: SupplierPrice | null; saving: number;
  savingMonth: number; rise: PriceRise | null; offers: (SupplierPrice & { inUse: boolean })[];
};
export type SupplierFilter = "all" | "cheaper" | "raised";
export type SupplierSort = "name" | "last" | "cheapest" | "saving" | "saving_month" | "rise";
export type SupplierPage = { rows: SupplierRow[]; total: number; counts: Record<SupplierFilter, number>; savingMonth: number };

/** One supplier's order: what to buy from them, at their price, and its total. */
export type ShoppingLine = { id: number; name: LocalText; unit: Unit; quantity: number; price: number; total: number };
export type ShoppingList = { days: 7 | 30; total: number; suppliers: { idSupplier: number; supplier: string; total: number; lines: ShoppingLine[] }[];
  unassigned: { id: number; name: LocalText; unit: Unit; quantity: number }[] };

export type Language = "en" | "ar" | "syr" | "ku";
export type PageQuery<S> = { sort: S; descending: boolean; language: Language; offset: number };

export interface InsightsDb {
  /** The base currency's code: every money value of the page is in it. */
  baseCurrency(): Promise<string>;
  /** Errors: NO_PERMISSION (not the owner, no advanced_reports), INVALID_VALUE. */
  forecast(q: PageQuery<ForecastSort>): Promise<ForecastPage>;
  waste(from: Date, q: PageQuery<WasteSort>): Promise<WastePage>;
  profit(from: Date, q: PageQuery<ProfitSort>): Promise<ProfitPage>;
  busyHours(from: Date): Promise<BusyHours>;
  suppliers(filter: SupplierFilter, q: PageQuery<SupplierSort>): Promise<SupplierPage>;
  /** What to buy for the next 7 or 30 days, grouped by each product's cheapest supplier (insight_shopping_list, 0356). */
  shoppingList(days: 7 | 30): Promise<ShoppingList>;
}
