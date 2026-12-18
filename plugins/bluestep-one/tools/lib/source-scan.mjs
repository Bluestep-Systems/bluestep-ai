/**
 * Reads a component repo's source the way the build gates need it: comments out, strings,
 * template literals and regex literals kept (a call or a GraphQL document lives in a string).
 * Shared by `required.mjs` (gate 3b) and the direct-call scanner.
 *
 * A removed comment keeps its line breaks, so an index in the stripped text sits on the same line
 * as in the file.
 */

import { existsSync, lstatSync, readdirSync } from "node:fs";
import path from "node:path";

export const SOURCE_EXT = /\.(ts|tsx|js|jsx|mjs|cjs|mts|cts)$/;
// A `/` after one of these, or after a keyword below, opens a regex; after anything else (a name, a
// number, `)`, `]`, `}`, `++`) it divides, or closes a JSX tag.
const REGEX_BEFORE = /[(,=:[!&|?{;*%<>~^]/;
const REGEX_KEYWORD = /^(return|typeof|instanceof|in|of|new|delete|void|throw|case|do|else|yield|await)$/;

/**
 * The index just past the string or template literal that opens at `start`. A quoted string ends at
 * its line's end at the latest. A template's `${…}` parts are read as code, so a string, a template or
 * a brace inside one does not end it. -1 when a template never closes (a lone backtick in JSX text).
 */
export function stringEnd(text, start) {
  const quote = text[start];
  let i = start + 1;
  while (i < text.length) {
    const c = text[i];
    if (c === "\\") i += 2;
    else if (c === quote) return i + 1;
    else if (c === "\n" && quote !== "`") return i;
    else if (quote === "`" && c === "$" && text[i + 1] === "{") {
      i = exprEnd(text, i + 2);
      if (i < 0) return -1;
    } else i++;
  }
  return quote === "`" ? -1 : text.length;
}

/** The index just past the `}` that closes a template's `${` part whose code starts at `start`; -1 when none. */
function exprEnd(text, start) {
  let depth = 1;
  let i = start;
  while (i < text.length) {
    const c = text[i];
    if (c === '"' || c === "'" || c === "`") {
      const end = stringEnd(text, i);
      if (end < 0) return -1;
      i = end;
    } else if (c === "/" && text[i + 1] === "/") {
      while (i < text.length && text[i] !== "\n") i++;
    } else if (c === "/" && text[i + 1] === "*") {
      const close = text.indexOf("*/", i + 2);
      if (close < 0) return -1;
      i = close + 2;
    } else if (c === "{") depth++, i++;
    else if (c === "}") {
      if (--depth === 0) return i + 1;
      i++;
    } else i++;
  }
  return -1;
}

/** The index just past the regex literal that opens at `start`; -1 when the line ends first (it was no regex). */
export function regexEnd(text, start) {
  let i = start + 1;
  let inClass = false;
  while (i < text.length && text[i] !== "\n") {
    const c = text[i];
    if (c === "\\") i += 2;
    else if (c === "[") (inClass = true), i++;
    else if (c === "]") (inClass = false), i++;
    else if (c === "/" && !inClass) {
      i++;
      while (i < text.length && /[a-z]/i.test(text[i])) i++;
      return i;
    }
    else i++;
  }
  return -1;
}

/**
 * The pieces of a text, in order, as `{ type, start, end }`: "line-comment" (up to its line break,
 * not including it), "block-comment", "string" (a quoted string or template literal), "regex", or
 * "code" (runs of everything else).
 */
function pieces(text) {
  const out = [];
  let prev = "";
  let word = "";
  let i = 0;
  let codeStart = -1;
  const flush = () => {
    if (codeStart >= 0) out.push({ type: "code", start: codeStart, end: i });
    codeStart = -1;
  };
  while (i < text.length) {
    const c = text[i];
    const next = text[i + 1];
    if (c === "/" && next === "/") {
      flush();
      const start = i;
      while (i < text.length && text[i] !== "\n") i++;
      out.push({ type: "line-comment", start, end: i });
    } else if (c === "/" && next === "*") {
      flush();
      const close = text.indexOf("*/", i + 2);
      const end = close < 0 ? text.length : close + 2;
      out.push({ type: "block-comment", start: i, end });
      i = end;
    } else if (
      (c === '"' || c === "'" || c === "`" || (c === "/" && (prev === "" || REGEX_BEFORE.test(prev) || REGEX_KEYWORD.test(word)))) &&
      (c === "/" ? regexEnd(text, i) : stringEnd(text, i)) >= 0
    ) {
      flush();
      const end = c === "/" ? regexEnd(text, i) : stringEnd(text, i);
      out.push({ type: c === "/" ? "regex" : "string", start: i, end });
      prev = c;
      word = "";
      i = end;
    } else {
      // A `/` that opens no regex, or a backtick that opens no template that closes, is plain code.
      if (codeStart < 0) codeStart = i;
      if (/[\w$]/.test(c)) word = /[\w$]/.test(text[i - 1] ?? "") ? word + c : c;
      else if (!/\s/.test(c)) word = "";
      if (!/\s/.test(c)) prev = c;
      i++;
    }
  }
  flush();
  return out;
}

/**
 * The text with every comment removed; strings, template literals and regex literals are kept. A
 * block comment becomes one space plus the line breaks it held; a line comment leaves its line
 * break.
 */
export function stripComments(text) {
  let out = "";
  for (const p of pieces(text)) {
    if (p.type === "block-comment") out += " " + text.slice(p.start, p.end).replace(/[^\n]/g, "");
    else if (p.type !== "line-comment") out += text.slice(p.start, p.end);
  }
  return out;
}

/**
 * Every quoted string and template literal outside comments, in order, as
 * `{ start, end, line, quote, body }`: `start` and `end` are indices in `text`, `line` counts from
 * 1, `body` is the text between the quotes (a template's `${…}` parts included).
 */
export function literals(text) {
  const out = [];
  let line = 1;
  let at = 0;
  for (const p of pieces(text)) {
    if (p.type !== "string") continue;
    for (; at < p.start; at++) if (text[at] === "\n") line++;
    const quote = text[p.start];
    const closed = p.end - p.start >= 2 && text[p.end - 1] === quote;
    out.push({ start: p.start, end: p.end, line, quote, body: text.slice(p.start + 1, closed ? p.end - 1 : p.end) });
  }
  return out;
}

/**
 * Every source file under `dir` (by SOURCE_EXT), skipping `node_modules`, `.git` and links (a link
 * may point out of the folder or back into it).
 */
export function walk(dir) {
  if (!existsSync(dir)) return [];
  const out = [];
  for (const name of readdirSync(dir)) {
    if (name === "node_modules" || name === ".git") continue;
    const full = path.join(dir, name);
    const stat = lstatSync(full);
    if (stat.isSymbolicLink()) continue;
    if (stat.isDirectory()) out.push(...walk(full));
    else if (SOURCE_EXT.test(name)) out.push(full);
  }
  return out;
}
