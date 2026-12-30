// What a game error report says (game_error, see telemetry.ts), so the team's email answers "what broke": the error's
// own words, where in the code, and nothing personal. Error texts are ours, the engine's or the browser's, but they can
// quote an address, a file on the player's disk or an ID, so describeError masks those before anything is sent.

const OWN_HOSTS = /(^|\.)(rtsai\.net|rtsai-play-cdn\.pages\.dev|rtsai-play\.vercel\.app)$/;
const FILE = /^[A-Za-z0-9_.-]{1,80}$/;

/** A link in an error: our own files keep their path (a missing file is then named), everything else is just "[link]". */
function link(raw: string) {
  const tail = /[.,:;]+$/.exec(raw)?.[0] ?? "";
  try {
    const url = new URL(raw.slice(0, raw.length - tail.length));
    if (/^https?:$/.test(url.protocol) && (OWN_HOSTS.test(url.hostname) || url.origin === location.origin)) return url.pathname + tail;
  } catch { /* not a complete address */ }
  return `[link]${tail}`;
}

/** An error's text without addresses, emails, disk paths, IDs, tokens or long quotations. */
export function maskText(text: string, max = 200) {
  return text.replace(/\s+/g, " ")
    .replace(/\b(?:https?|wss?|blob|data|file|capacitor):[^\s"'<>()]+/gi, link)
    .replace(/[^\s"'<>@]+@[^\s"'<>@]+\.[a-z]{2,}/gi, "[email]")
    .replace(/\b[a-z]:\\[^"'<>|]*|(^|[\s"'(])\/(?:Users|home|private|var|mnt)\/[^\s"'<>)]*/gi, "$1[path]")
    .replace(/\b\d{1,3}(?:\.\d{1,3}){3}\b/g, "[ip]")
    .replace(/\b(?=[\w-]*\d)(?=[\w-]*[a-z])[\w-]{20,}\b/gi, "[id]")
    .replace(/"[^"]{40,}"/g, '"[text]"')
    .trim().slice(0, max);
}

/** The places in a stack, innermost first: "file.js:line:column" for the page and worker, "Class.Method" for the engine. */
export function stackPlaces(stack: string, max = 6) {
  const places: string[] = [];
  for (const line of stack.split("\n")) {
    const engine = /^\s*at ((?:[A-Za-z_][\w`]*[.+/]){1,10}[\w.<>`]+)\s?[([]/.exec(line)?.[1];
    // "at name (https://host/assets/x.js:1:2)" in Chrome and Edge, "name@https://host/assets/x.js:1:2" in Firefox and Safari.
    const script = /([^/\\\s()@]+?\.m?js)(?:\?[^:\s)]*)?:(\d+):(\d+)\)?\s*$/.exec(line);
    const place = script && FILE.test(script[1]) ? `${script[1]}:${script[2]}:${script[3]}`
      : engine && /^(OpenRA|System|Microsoft|RTSAI|Rtsai)\b/.test(engine) ? engine.slice(0, 90) : null;
    if (place && places.at(-1) !== place) places.push(place);
    if (places.length >= max) break;
  }
  return places;
}

export type ErrorDetails = { message: string; error?: string; code?: string; at?: string; stack?: string };

/** `text` is the browser's own line for an event without an error object. A rejected plain value is never quoted. */
export function describeError(error: unknown, text = "", at?: { file?: string; line?: number; column?: number }): ErrorDetails {
  const known = error instanceof Error;
  const name = known && /^[A-Za-z]{1,40}$/.test(error.name) ? error.name : "Error";
  const code = known ? (error as { code?: unknown }).code : undefined;
  const places = known ? stackPlaces(error.stack ?? "") : [];
  if (!places.length && at?.file) {
    let file = "";
    try { file = new URL(at.file, location.href).pathname.split("/").pop() ?? ""; } catch { /* unknown place */ }
    if (FILE.test(file)) places.push(`${file}:${at.line || 0}:${at.column || 0}`);
  }
  return {
    message: maskText(known ? error.message : text) || (known ? name : `Failed without an error (${error === null ? "null" : typeof error})`),
    error: name,
    code: typeof code === "string" && /^[a-z0-9/_-]{1,60}$/i.test(code) ? code : undefined,
    at: places[0],
    stack: places.length > 1 ? joined(places.slice(1)) : undefined,
  };
}

/** The runtime's own report: its first line says what failed, the rest are stacks and the engine's last log lines. */
export function describeRuntimeError(report: string): ErrorDetails {
  const [first = "", ...rest] = report.split("\n");
  const places = stackPlaces(rest.join("\n"));
  return { message: maskText(first) || "unknown", at: places[0], stack: places.length > 1 ? joined(places.slice(1)) : undefined };
}

/** The website keeps 300 characters of a value: whole places only. */
function joined(places: string[]) {
  let out = "";
  for (const place of places) { if (out.length + place.length + 3 > 300) break; out += (out ? " < " : "") + place; }
  return out || undefined;
}
