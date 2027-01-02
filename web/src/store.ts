// App state shared by the game controller (writes) and the React HUD (reads through selectors, so a 25 Hz UI
// update only re-renders the components whose slice changed).

import { initialCoCommander, type CoCommanderState } from "./cocommander";
import { companionDeveloperTools } from "./companion-policy";
import { create } from "zustand";
import type { CatalogQueue, LazyStats, SetupData, StartInfo, UiState } from "./sim/protocol";
import type { SandboxState } from "./sandbox";
import type { EditorState } from "./editor";
import type { MissionSpec, Operation } from "./mission";
import type { BattleSetup } from "./battle-setups";

export type Phase = "boot" | "setup" | "loading" | "playing" | "error";

export interface Perf {
  fps: number;
  frameMs: number;
  simTickMs: number;
  engineTickMs: number;
  buildMs: number;
  tps: number;
  lateTicks: number;
  draws: number;
  heapMB: number;
  managedMB: number;
  tick: number;
  syncHash: number;
  latency: number[]; // input -> first frame drawn from the tick that executed the order (ms)
  missed: number;
}

export interface Store {
  phase: Phase;
  stage: string;
  detail: string;
  error: string;
  runtime: string;
  shared: boolean;
  privateContent: boolean;
  /** "" (the RA2 mod with the player's own files) or "public" (the standalone game). */
  profile: string;
  /**
   * Actor type -> display name, for actors the build menu does not list: every actor's from the mod's messages (the
   * worker's ready message, sim/fluent-names.ts), then the engine's unit names over them (Game.loadActorLabels).
   */
  actorLabels: Record<string, string>;
  setup: SetupData | null;
  preparedMap: string | null;
  preparing: string | null;
  /** Why a saved map couldn't be loaded (shown on the setup screens), by engine map id. */
  mapErrors: Record<string, string>;
  previews: Record<string, string>; // map id -> object URL of map.png
  icons: Record<string, string | null>; // actor -> object URL of its cameo (null: none)
  /** "type@owner" -> an actor drawn from its own sprites, for actors without a real cameo (ui/actor-display.ts); "" none. */
  actorPictures: Record<string, string>;
  info: StartInfo | null;
  ui: UiState | null;
  catalog: CatalogQueue[];
  tab: string;
  cursor: string;
  statsOpen: boolean;
  menuOpen: boolean;
  /** The hotkey sheet (?). */
  keysOpen: boolean;
  /** DisableUserInterface (Shift+=): the HUD hidden, the battlefield only. */
  uiHidden: boolean;
  /** The page runs inside the phone app (mobile/assets/bridge.js sets it), which draws its own controls. */
  appShell: boolean;
  /** The feedback dialog is open (the phone app steps its controls aside for it). */
  feedbackOpen: boolean;
  /** How the phone app's last report is doing, sent behind the game: "", "sending", "sent" or "waiting" (tries again). */
  feedbackReport: "" | "sending" | "sent" | "waiting";
  /** Browser strategy adviser, with an optional local model/voice companion on development servers. */
  cc: CoCommanderState;
  ccAvailable: boolean;
  ccLocalAvailable: boolean;
  /** Prebaked sprite sheets of the prepared map on the GPU (the world waits for them). */
  sheets: { uploaded: number; total: number };
  paused: boolean;
  timings: Record<string, number>;
  downloads: Record<string, number>;
  lazy: LazyStats | null;
  startMs: number;
  perf: Perf;
  verify: string;
  sandbox: SandboxState | null;
  /** The map editor (editor.ts); null until it is first opened. */
  editor: EditorState | null;
  /** A mission from the Earth studio, waiting for the battle simulator to place it (App.tsx). */
  pendingMission: MissionSpec | null;
  /**
   * The battle the map editor was opened from (the simulator's "Edit map"): its whole setup, laid out again on the
   * changed map when the editor hands back. Null when the editor was opened from the menu.
   */
  battleReturn: { setup: Omit<BattleSetup, "id" | "name" | "savedAt">; operation: Operation | null } | null;
  /** ?shot=1: project art only (screenshots that may leave this machine): no terrain, map previews or EA cameos. */
  publicShot: boolean;
  /** The WebGL context: ok; lost (waiting for the browser); restoring (rebuilding, sheets on their way); failed. */
  graphics: "ok" | "lost" | "restoring" | "failed";
  /** The battlefield review (Coach.tsx), opened from its button or, on short screens, from the game menu. */
  reviewOpen: boolean;
  /** Short screens: the sidebar folded away to give the battlefield the whole width (Hud.tsx SidebarHandle). */
  sidebarCollapsed: boolean;
  /** The cell grid over the battlefield (ui/GridToggle.tsx, render/grid.ts); kept in the preferences. */
  grid: boolean;
  /** Every unit's weapon reach drawn on the ground (the Ranges button); kept in the preferences. */
  ranges: boolean;
  /** The battle simulator's field panel: readout, who fell when, everything on the field (ui/BattleBoard.tsx). */
  board: boolean;
  /** The actor the battle simulator shows on its card (ui/Inspector.tsx): clicked on the field or in the list. */
  inspect: number | null;
  set: (p: Partial<Store>) => void;
}

export const useStore = create<Store>((set) => ({
  phase: "boot",
  stage: "",
  detail: "",
  error: "",
  runtime: "aot",
  shared: false,
  privateContent: false,
  profile: "",
  actorLabels: {},
  setup: null,
  preparedMap: null,
  preparing: null,
  mapErrors: {},
  previews: {},
  icons: {},
  actorPictures: {},
  info: null,
  ui: null,
  catalog: [],
  tab: "Building",
  cursor: "default",
  statsOpen: false,
  menuOpen: false,
  keysOpen: false,
  uiHidden: false,
  appShell: false,
  feedbackOpen: false,
  feedbackReport: "",
  cc: initialCoCommander(companionDeveloperTools),
  ccAvailable: false,
  ccLocalAvailable: false,
  sheets: { uploaded: 0, total: 0 },
  paused: false,
  timings: {},
  downloads: {},
  lazy: null,
  startMs: 0,
  perf: { fps: 0, frameMs: 0, simTickMs: 0, engineTickMs: 0, buildMs: 0, tps: 0, lateTicks: 0, draws: 0, heapMB: 0, managedMB: 0, tick: 0, syncHash: 0, latency: [], missed: 0 },
  verify: "",
  sandbox: null,
  editor: null,
  pendingMission: null,
  battleReturn: null,
  publicShot: new URLSearchParams(typeof location !== "undefined" ? location.search : "").get("shot") === "1",
  graphics: "ok",
  reviewOpen: false,
  sidebarCollapsed: false,
  grid: false,
  ranges: false,
  board: true,
  inspect: null,
  set: (p) => set(p),
}));

export const store = {
  get: () => useStore.getState(),
  set: (p: Partial<Store>) => useStore.getState().set(p),
};

export function percentile(v: number[], q: number) {
  if (!v.length) return 0;
  const s = [...v].sort((a, b) => a - b);
  return s[Math.min(s.length - 1, Math.floor(q * s.length))];
}
