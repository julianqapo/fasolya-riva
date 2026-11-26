// shared/ui/layout-class.ts — the one place the breakpoints live (CLAUDE.md section 6: page.tsx picks the view file;
// view files contain no breakpoint checks). Phone below 768px wide, tablet below 1200px, desktop from 1200px.
export type LayoutClass = "phone" | "tablet" | "desktop";

export const BREAKPOINTS = { tablet: 768, desktop: 1200 } as const;

export function layoutClassFor(width: number): LayoutClass {
  return width < BREAKPOINTS.tablet ? "phone" : width < BREAKPOINTS.desktop ? "tablet" : "desktop";
}
