// apps/staff/app/boot.ts — what the staff app puts in <head> before the first frame (CLAUDE.md section 6): the motion
// tokens and every type's theme CSS, and the boot script that puts the remembered theme and language on <html>. Used by
// layout.tsx and by global-error.tsx, which replaces the layout when the app crashes and must draw the same colours.
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import themes from "../themes/index.ts";
import { APP_TYPE } from "../business-types/current.ts";

export const css = [motionCss(), ...Object.values(themes).map(themesCss)].join("\n");
// the first frame's theme comes from the themes of the type the address names (restaurant.fasolya.com → the restaurant's),
// read before anything is drawn; an address that names no type uses the app's type (business-types/current.ts)
const boots = Object.entries(themes).map(([type, list]) => `${JSON.stringify(type)}:function(){${bootScript(list)}}`).join(",");
export const boot = `(function(){var b={${boots}};(b[location.hostname.split(".")[0].toLowerCase()]||b[${JSON.stringify(APP_TYPE)}])()})()`;
