// The public page's source maps, kept only so that an error email can name the source line (RTSAI-Web
// lib/error-source.ts reads assets/<script>.js.map when a game_error arrives). Players never download them: the build is
// "hidden", so no script names its map. Each one is trimmed to positions and names, without the sources' text, and its
// sources are named from the repository's root ("web/src/game.ts") instead of the building machine's folders.
import fs from "node:fs";
import path from "node:path";

export function sourceName(source) {
  const s = source.replaceAll("\\", "/");
  const own = /(?:^|\/)(node_modules\/(?!.*\/node_modules\/).*)$/.exec(s) ?? /(?:^|\/)(RTSAI-Web\/.*)$/.exec(s) ?? /(?:^|\/)(web\/src\/.*)$/.exec(s) ?? /(?:^|\/)(src\/.*)$/.exec(s);
  if (!own) return s.split("/").filter((part) => part && part !== "..").slice(-3).join("/");
  return own[1].startsWith("src/") ? `web/${own[1]}` : own[1];
}

/** keep: false deletes them (a page without error reports). Returns what is left, for the record. */
export function trimErrorMaps(out, keep) {
  const dir = path.join(out, "assets");
  let files = 0, bytes = 0;
  for (const name of fs.existsSync(dir) ? fs.readdirSync(dir) : []) {
    if (!name.endsWith(".map")) continue;
    const file = path.join(dir, name);
    if (!keep || !name.endsWith(".js.map")) { fs.rmSync(file); continue; }
    const { version, sources, names, mappings } = JSON.parse(fs.readFileSync(file, "utf8"));
    const text = JSON.stringify({ version, sources: sources.map((s) => sourceName(s ?? "")), names, mappings });
    fs.writeFileSync(file, text);
    files++; bytes += text.length;
  }
  return { files, bytes };
}
