// shared/ui/help-check.ts — finds every button on a page and the help id it carries (data-help), by reading the page's
// view files as code (the TypeScript parser, not text search, so a multi-line button or an arrow in onClick never
// fools it). Used by help-check.test.ts: "every button on every screen must be explained" (ui-instructions.txt
// section 7; CLAUDE.md section 7).
import ts from "typescript";
import { panelHelp, sidebarHelp } from "./help.ts";

/** What counts as a button: a <button>, the shared <Button>, a link (<a href>), and anything else tapped (onClick). */
const BUTTON_TAGS = new Set(["button", "Button", "Switch", "Checkbox", "TileStrip", "TileAdd", "Choice", "ChipSelect"]);   // tapped like buttons: they need help too
/** The shared help entries a button may point to by name instead of by text. */
const NAMED: Record<string, string> = { "panelHelp.id": panelHelp.id, "sidebarHelp.id": sidebarHelp.id };

export type FoundButton = { tag: string; line: number; help: string | null };

/** Every button in one .tsx file, with its help id (null = none, which the check refuses). */
export function findButtons(source: string, fileName = "page.tsx"): FoundButton[] {
  const file = ts.createSourceFile(fileName, source, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const found: FoundButton[] = [];
  const visit = (node: ts.Node) => {
    if (ts.isJsxOpeningElement(node) || ts.isJsxSelfClosingElement(node)) {
      const tag = node.tagName.getText(file);
      const attrs = new Map(node.attributes.properties.filter(ts.isJsxAttribute).map((a) => [a.name.getText(file), a]));
      // a file input is tapped too (it opens the device's photo picker): it needs its help like a button
      const fileInput = tag === "input" && /"file"/.test(attrs.get("type")?.initializer?.getText(file) ?? "");
      if (BUTTON_TAGS.has(tag) || (tag === "a" && attrs.has("href")) || attrs.has("onClick") || fileInput) {
        const help = attrs.get("data-help")?.initializer;
        let id: string | null = null;
        if (help && ts.isStringLiteral(help)) id = help.text;
        else if (help && ts.isJsxExpression(help) && help.expression) id = NAMED[help.expression.getText(file)] ?? `{${help.expression.getText(file)}}`;
        found.push({ tag, line: file.getLineAndCharacterOfPosition(node.getStart(file)).line + 1, help: id });
      }
    }
    ts.forEachChild(node, visit);
  };
  visit(file);
  return found;
}
