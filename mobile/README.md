# RTS AI phone test app

Phase 0 of the mobile plan (owner's Flutter / App Store question, 21 December 2026): the web game inside a Flutter
shell, to measure whether memory and speed hold up on a real iPhone or iPad before any store work. It is a test app,
not the store app: nothing here is submitted to Apple.

## What it does

- **Play**: the game full screen in a WKWebView, landscape, with the app's own controls drawn by Flutter over the
  battlefield (owner, 23 December 2026: "it has to have its own interface ... a circular menu that expands"):
  - one round button for each thing to do, at the right thumb (owner, 2 January 2027: one menu for everything took too
    many taps). **Build** opens straight on the structures, **Train** on the units, **Powers** on the support powers. Each
    is a wheel (`lib/hud/wheel.dart`): tap through it, or press the button and slide to a choice and let go. Hold a
    queued item to put it on hold. Names, costs, requirements, progress and cameos all come from the engine
    (`assets/bridge.js`), never from the app;
  - **tap a building** to go into it: what it makes, Repair, Gather point, Primary and Sell (which asks first). Closing
    its wheel lets go of it. Repair and Sell need a runtime with the `repair-selected` and `sell-selected` commands
    (`sim/OpenRA.WebSim/Ui.cs`);
  - at the top, what is selected with **Orders** and **Deselect**, the current mode with Cancel, and Place for a finished
    building; money and power; the squads at the left edge (tap selects, hold saves), with All for the whole army.
  The web HUD is hidden during a match (the store's `uiHidden`); the battlefield keeps the game's own touch controls
  (`web/src/touch.ts`: tap to select or order, drag for a box, pinch and pan, long-press to order onto own units).
  Not yet: minimap, mission objectives panel, co-commander, multiplayer chat. Interaction prototype:
  `/mnt/project-files/mobile-app-plan/wheel/` (the "Command wheel prototype" artifact).
- **Run test**: plays three scenarios from `scenarios/` for a minute each (the skirmish against the normal bot, the
  original-art battle, the 200-unit battle) with the same steps as `tools/release-smoke.mjs`, and records once a
  second: frames drawn, engine tick time, late ticks, WASM memory, actors. Every 5 seconds it also records the phone's
  heat (thermal state) and the app's own memory. If iOS ends the web view's process (out of memory), the run says so.
- Results are saved as JSON under Files > On My iPhone > RTS AI > benchmarks, and **Copy results** puts them on the
  clipboard.

Three places to get the game from:

| Source | What | Notes |
|---|---|---|
| Live site | https://rtsai.net/play/ | Sign in on the page with email and password. Google sign-in is blocked inside apps. |
| Bundled | a build copied into the app | Offline, no sign-in, served by `lib/game_server.dart` on 127.0.0.1 with the build's own `_headers` (COOP/COEP, brotli). This is how a store app would run. |
| URL | any address | e.g. a PC on the same Wi-Fi running `node tools/static-serve.mjs`. Not cross-origin isolated over plain http on a LAN address, so slower. |

## Running it on an iPhone

Needs a Mac with Xcode and Flutter (3.50 or later), an Apple ID signed in to Xcode (a free one installs on your own
phone for 7 days; the paid Developer Program, 99 USD a year, is needed for TestFlight), and the phone connected by
cable with Developer Mode on (Settings > Privacy & Security).

```sh
cd mobile
flutter pub get
open ios/Runner.xcworkspace     # Runner > Signing & Capabilities: pick your team, the bundle id is net.rtsai.app (store/README.md)
flutter run --release           # with the phone plugged in; --release matters, debug builds are much slower
```

### Bundling the game: no original Red Alert art or sound

The app carries no original EA (Westwood) art, voices or sounds (owner, 2 January 2027). EA's modding guidelines allow
them only in free, non-commercial builds, and an App Store app is neither. The web game on rtsai.net keeps them. The
app's data is the standalone game: the project's own art and sound, with the nine original countries drawn in stand-in
art. The maps by Westwood Studios stay out for the same reason (`--no-original-maps`). `build-public.mjs --app` refuses
data that carries any original file or map, and the app's page shows no EA notice.

```sh
python tools/public.py --inputs .inputs --out build/app-inputs --project-art-only --no-original-maps   # isometric, stand-in art
# then the AOT runtime into build/app-inputs/data/public/wasm-aot, as for the public build (docs/DEPLOY-PUBLIC.md)
node tools/build-public.mjs --app --data build/app-inputs/data/public --out build/mobile-web
node mobile/tools/stage-game.mjs --from build/mobile-web       # copies it into mobile/game/ (ignored by Git)
node mobile/tools/stage-game.mjs --from build/mobile-web --android   # or into Android's install-time asset pack (android/game), for flutter build appbundle
```

Classic is not in the app: the phone menu has no way to open it. To add it, build it into its own folder
(`public.py --game-mode classic --no-original-maps --out build/app-inputs-classic`; an existing folder is refused) and
pass `--classic-data build/app-inputs-classic/data/public-classic`.

`--app` keeps accounts (feedback works, signed out too) and calls the website's APIs through the app's local server.
`--nogate` builds have no accounts, multiplayer or feedback; never deploy either.

## What the numbers mean

The home screen marks each scenario good, borderline or too heavy against the plan's phone budget: at least 30 frames
a second, engine ticks under 25 ms (a tick has 40 ms), WASM memory at most 300 MB. The desktop reference
(docs/PERFORMANCE.md) is 330 to 476 MB of WASM memory per match.

The web view's content runs in a separate WebKit process whose memory iOS does not report to the app. The WASM figure
is the engine's own heap; for the whole process, attach Xcode's Instruments or Safari's Web Inspector (the view is
inspectable: Safari > Develop > the phone).
