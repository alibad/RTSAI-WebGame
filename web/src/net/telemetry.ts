// What the game reports (see net/track.ts): loading, each match's start and end, and fatal errors. Multiplayer and
// the AI co-commander report their own events where they happen.
import type { Game } from "../game";
import { useStore } from "../store";
import { track } from "./track";
import { gpuInfo } from "../gpu";
import { describeError, describeRuntimeError, type ErrorDetails } from "./error-report";

type Scenario = { map?: string; mission?: string; multiplayer?: boolean; sandbox?: boolean; webReplay?: unknown; players?: { client?: number; bot?: string }[] };

type Situation = () => Record<string, string | number | boolean | undefined>;

/** One error for the event log. Google Analytics gets only the kind of failure; the details go to the team's own log. */
function reportError(where: string, details: ErrorDetails, situation: Situation) {
  track("game_error", { where, ...details, ...situation() }, { where, message: details.error ?? "Error" });
}

let pageErrorsInstalled = false;
/** Report uncaught page failures: what failed and where in the code, masked (error-report.ts), never a rejected value. */
function installPageErrorReporting(situation: Situation) {
  if (pageErrorsInstalled) return;
  pageErrorsInstalled = true;
  const seen = new Set<string>();
  const report = (where: string, error: unknown, text?: string, at?: { file?: string; line?: number; column?: number }) => {
    try {
      // The browser postponing a layout measurement: nothing failed.
      if (/^ResizeObserver loop/.test(text ?? "")) return;
      const details = describeError(error, text, at);
      const signature = `${where}:${details.message}:${details.at ?? ""}`;
      if (seen.has(signature) || seen.size >= 20) return;
      seen.add(signature);
      reportError(where, details, situation);
    } catch { /* Diagnostics must never cause another page failure. */ }
  };
  window.addEventListener("error", (event) => report("page", event.error, event.message, { file: event.filename, line: event.lineno, column: event.colno }));
  window.addEventListener("unhandledrejection", (event) => report("promise", event.reason));
}

export function installTelemetry(game: Game) {
  let loaded = false, match: { kind: string; at: number; ended: boolean; map?: string; faction?: string } | null = null;
  const mode = () => useStore.getState().profile === "public-classic" ? "classic" : "isometric";
  const minutes = () => match ? Math.round((performance.now() - match.at) / 6000) / 10 : undefined;
  // What the player was doing, for an error's report.
  const situation: Situation = () => {
    const inMatch = match && !match.ended ? match : null;
    return { screen: inMatch ? "match" : loaded ? "menu" : "loading", kind: inMatch?.kind, map: inMatch?.map, faction: inMatch?.faction,
      minutes: inMatch ? minutes() : undefined, mode: mode(), gpu: gpuInfo().software ? "software" : "hardware",
      version: (import.meta.env.VITE_GAME_COMMIT as string | undefined)?.slice(0, 12) || undefined };
  };
  installPageErrorReporting(situation);
  const end = (result: string) => {
    if (!match || match.ended) return;
    match.ended = true;
    track("match_ended", { kind: match.kind, result, minutes: minutes(), mode: mode(),
      map: match.map, faction: match.faction });
  };
  window.addEventListener("rtsai:world-started", () => {
    let s: Scenario = {};
    try { s = JSON.parse(game.scenarioJson || "{}"); } catch { /* reported without details */ }
    if (s.webReplay) return; // watching a replay is not playing a match
    const kind = s.multiplayer ? "multiplayer" : s.mission ? "campaign" : s.sandbox ? "scenario" : "skirmish";
    const info = useStore.getState().info, local = info?.players.find(p => p.name === info.localPlayer);
    const map = s.mission ?? s.map, faction = local?.faction;
    match = { kind, at: performance.now(), ended: false, map, faction };
    track("match_started", { kind, mode: mode(), map, faction, players: s.players?.length });
  });
  useStore.subscribe((s, prev) => {
    if (!loaded && s.phase === "setup") { loaded = true; track("game_loaded", { mode: mode(), seconds: Math.round(performance.now() / 100) / 10, gpu: gpuInfo().software ? "software" : "hardware" }); }
    const win = s.ui?.win, before = prev.ui?.win;
    if (win !== before && (win === "Won" || win === "Lost")) end(win === "Won" ? "won" : "lost");
    if (s.phase === "setup" && prev.phase === "playing") end("left");
    if (s.phase === "error" && prev.phase !== "error") {
      const now = situation(); // before the match counts as ended
      end("error");
      reportError("runtime", describeRuntimeError(s.error || "unknown"), () => now);
    }
  });
}
