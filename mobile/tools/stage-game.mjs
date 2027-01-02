// Copies a built web game into the phone test app (mobile/game/, ignored by Git) and lists its folders as Flutter
// assets, so `flutter build ios` bundles it and the app serves it offline (lib/game_server.dart).
//   node tools/build-public.mjs --app --out build/mobile-web         (in RTSAI-WebGame, on the build PC; --app keeps accounts for feedback)
//   node mobile/tools/stage-game.mjs --from build/mobile-web [--android] [--with-art-pack]
//   node mobile/tools/stage-game.mjs --clear                          (back to no bundled game)
// Only a nogate build is accepted: the sign-in gate needs rtsai.net's own origin, which a bundled page doesn't have.
// web-art.pack (about 108 MB, read only for sprites the prebaked sheets lack) is left out unless asked for.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const mobile = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const argv = process.argv.slice(2);
const opt = (k) => { const i = argv.indexOf(`--${k}`); return i >= 0 ? argv[i + 1] : undefined; };
// --android: into Android's install-time asset pack instead (android/game), not Flutter's assets. One at a time: the
// other platform's copy goes, so a build never carries the game twice.
const android = argv.includes("--android");
const places = { ios: path.join(mobile, "game"), android: path.join(mobile, "android/game/src/main/assets/game") };
const target = android ? places.android : places.ios;
const clear = () => { for (const p of Object.values(places)) fs.rmSync(p, { recursive: true, force: true }); };
const pubspec = path.join(mobile, "pubspec.yaml");
const BEGIN = "    # game-assets:begin", END = "    # game-assets:end";

function writeAssetBlock(dirs) {
  const text = fs.readFileSync(pubspec, "utf8");
  const a = text.indexOf(BEGIN), b = text.indexOf(END);
  if (a < 0 || b < a) throw new Error("pubspec.yaml lost its game-assets markers");
  const head = text.slice(0, text.indexOf("\n", a) + 1);
  fs.writeFileSync(pubspec, head + dirs.map((d) => `    - ${d}\n`).join("") + text.slice(b));
}

if (argv.includes("--clear")) {
  clear();
  writeAssetBlock([]);
  console.log("No bundled game.");
  process.exit(0);
}

const from = opt("from") && path.resolve(process.cwd(), opt("from"));
if (!from || !fs.existsSync(path.join(from, "index.html"))) throw new Error("usage: stage-game.mjs --from <build-public output with index.html>");
const build = JSON.parse(fs.readFileSync(path.join(from, "BUILD.json"), "utf8"));
if (build.signInGate !== false) throw new Error(`${from} has the sign-in gate: build it with tools/build-public.mjs --nogate`);

const skip = (rel) => rel === "vercel.json" || (!argv.includes("--with-art-pack") && rel.endsWith("web-art.pack"));
clear();
const dirs = new Set(["game/"]);
let files = 0, bytes = 0;
const walk = (dir) => {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const src = path.join(dir, e.name);
    const rel = path.relative(from, src).split(path.sep).join("/");
    if (e.isDirectory()) { walk(src); continue; }
    if (skip(rel)) continue;
    const dst = path.join(target, rel);
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(src, dst);
    dirs.add(`game/${path.posix.dirname(rel) === "." ? "" : path.posix.dirname(rel) + "/"}`);
    files++;
    bytes += fs.statSync(src).size;
  }
};
walk(from);
writeAssetBlock(android ? [] : [...dirs].sort());
console.log(`Staged ${files} files, ${(bytes / 1048576).toFixed(0)} MB, in ${dirs.size} folders (runtime ${build.rtRoot}, data ${build.dataRoot}).`);
console.log(android ? "Next: flutter build appbundle." : "Next: flutter build ios (or open ios/Runner.xcworkspace in Xcode and run on the phone).");
