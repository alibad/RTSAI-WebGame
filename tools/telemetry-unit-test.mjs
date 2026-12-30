// What the game reports to the website (web/src/net/track.ts, telemetry.ts), without a browser or Firebase:
//  - game_loaded, match_started, match_ended, multiplayer_created, multiplayer_joined, multiplayer_started, ai_assist and
//    game_error go to the site's POST /api/event (its weekly digest rolls them up); feedback goes through /api/feedback;
//  - match_ended carries the same map and faction as match_started (a mission's id, else the map);
//  - Google Analytics is on unless the player turned it off on rtsai.net (localStorage rtsai.consent.v1), never ads signals;
//  - nothing is sent without a configured account, and a failing analytics call never throws into the game.
//   node tools/telemetry-unit-test.mjs
import fs from 'node:fs';
import assert from 'node:assert/strict';
import ts from '../web/node_modules/typescript/lib/typescript.js';

const moduleUrl = (file, replace) => {
  const code = ts.transpileModule(replace(fs.readFileSync(file, 'utf8')), { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ES2022 } }).outputText;
  return `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`;
};

// track.ts with the account stubbed: siteApi records its calls; GA is off (no measurement id).
globalThis.__site = [];
globalThis.__account = { configured: true, failing: false };
const trackUrl = moduleUrl('web/src/net/track.ts', (s) => s
  .replace(/import \{[^}]*\} from "\.\/account";/, `const accountsConfigured = globalThis.__account.configured;
const currentUser = async () => null, firebaseApp = async () => ({});
const siteApi = (path, body) => { if (globalThis.__account.failing) return Promise.reject(new Error('offline')); globalThis.__site.push({ path, ...body }); return Promise.resolve(null); };`)
  .replaceAll('import.meta.env', '({})'));
const { track, SERVER_EVENTS } = await import(trackUrl);
const settle = () => new Promise((r) => setTimeout(r, 0));

for (const name of ['game_loaded', 'match_started', 'match_ended', 'multiplayer_created', 'multiplayer_joined', 'multiplayer_started', 'ai_assist', 'game_error'])
  assert(SERVER_EVENTS.has(name), `${name} goes to /api/event`);
assert(!SERVER_EVENTS.has('feedback_sent'), 'feedback reaches the site through /api/feedback');
track('match_ended', { kind: 'skirmish', map: 'twin-fords', faction: 'saudi' });
track('multiplayer_created'); track('multiplayer_joined'); track('game_loaded', { mode: 'isometric' }); track('feedback_sent', { category: 'bug' });
await settle();
assert.deepEqual(globalThis.__site.map((c) => c.name), ['match_ended', 'multiplayer_created', 'multiplayer_joined', 'game_loaded']);
assert(globalThis.__site.every((c) => c.path === '/api/event'));
assert.deepEqual(globalThis.__site[0].props, { kind: 'skirmish', map: 'twin-fords', faction: 'saudi' });

// A failing site call is swallowed (fire and forget).
globalThis.__account.failing = true;
assert.doesNotThrow(() => track('match_ended', { kind: 'skirmish' }));
await settle();
globalThis.__account.failing = false;

// Google Analytics is on unless the player turned it off on the website's account page (localStorage rtsai.consent.v1,
// RTSAI-Web lib/consent.ts; owner, 1 Nov 2026: no banner). The first-party /api/event counting does not depend on it.
const { analyticsAllowed, CONSENT_KEY } = await import(trackUrl);
assert.equal(CONSENT_KEY, 'rtsai.consent.v1');
for (const raw of [null, undefined, '', 'not json', 'null', '{}', JSON.stringify({ analytics: 'granted', at: '2026-11-01T12:00:00.000Z' })])
  assert.equal(analyticsAllowed(raw), true, `${raw} leaves analytics on`);
assert.equal(analyticsAllowed(JSON.stringify({ analytics: 'denied' })), false, 'turned off on the account page');
const gaLog = [], stored = new Map();
let onStorage = null;
globalThis.__A = { isSupported: async () => true, getAnalytics: () => { gaLog.push('load'); return {}; }, setConsent: (c) => gaLog.push(['consent', c]),
  setUserId() {}, setUserProperties() {}, logEvent: (_, name) => gaLog.push(['event', name]), setAnalyticsCollectionEnabled: (_, on) => gaLog.push(['collect', on]) };
globalThis.localStorage = { getItem: (key) => stored.get(key) ?? null };
globalThis.addEventListener = (type, f) => { if (type === 'storage') onStorage = f; };
const { track: gaTrack } = await import(moduleUrl('web/src/net/track.ts', (s) => s
  .replace(/import \{[^}]*\} from "\.\/account";/, `const accountsConfigured = true;
const currentUser = async () => null, firebaseApp = async () => ({});
const siteApi = (path, body) => { globalThis.__site.push({ path, ...body }); return Promise.resolve(null); }; // with GA`)
  .replace('import("firebase/analytics")', 'Promise.resolve(globalThis.__A)')
  .replaceAll('import.meta.env', '({ VITE_FIREBASE_MEASUREMENT_ID: "G-TEST" })')));
const flush = async () => { for (let i = 0; i < 4; i++) await settle(); };
const consentMode = (granted) => ['consent', { analytics_storage: granted ? 'granted' : 'denied', ad_storage: 'denied', ad_user_data: 'denied', ad_personalization: 'denied' }];
stored.set(CONSENT_KEY, JSON.stringify({ analytics: 'denied' }));
globalThis.__site.length = 0;
gaTrack('match_started', { kind: 'skirmish' }); await flush();
assert.deepEqual(gaLog, [], 'turned off: Google Analytics is not even loaded');
assert.equal(globalThis.__site.length, 1, 'first-party counting goes on when it is off');
stored.delete(CONSENT_KEY);
gaTrack('match_ended', { kind: 'skirmish' }); await flush();
assert.deepEqual(gaLog, [consentMode(true), 'load', ['event', 'match_ended']], 'no choice: analytics storage only, no ads signals, then the event');
stored.set(CONSENT_KEY, JSON.stringify({ analytics: 'denied' }));
onStorage({ key: CONSENT_KEY });
gaTrack('match_ended', { kind: 'skirmish' }); await flush();
assert.deepEqual(gaLog.slice(3), [['collect', false], consentMode(false)], 'turned off in another tab: collection stops, no further event');
delete globalThis.localStorage; delete globalThis.addEventListener;

// telemetry.ts: match_ended repeats match_started's map and faction.
const calls = [];
globalThis.__track = (name, props, forAnalytics) => calls.push({ name, props, ...(forAnalytics ? { forAnalytics } : {}) });
const listeners = [];
const state = { profile: 'public', phase: 'setup', ui: null, info: { localPlayer: 'Me', players: [{ name: 'Me', faction: 'russia' }, { name: 'Bot', faction: 'america' }] } };
globalThis.__store = { getState: () => state, subscribe: (f) => listeners.push(f) };
globalThis.window = new EventTarget();
const reportUrl = moduleUrl('web/src/net/error-report.ts', (s) => s);
const telemetryUrl = moduleUrl('web/src/net/telemetry.ts', (s) => s
  .replace('import { useStore } from "../store";', 'const useStore = globalThis.__store;')
  .replace('import { track } from "./track";', 'const track = (...a) => globalThis.__track(...a);')
  .replace('import { gpuInfo } from "../gpu";', 'const gpuInfo = () => ({ software: false });')
  .replace('from "./error-report"', `from "${reportUrl}"`)
  .replaceAll('import.meta.env', '({ VITE_GAME_COMMIT: "341d2c2df05edcc8768bcac4f574835406890714" })')
  .replace(/import type [^;]*;/, ''));
const { installTelemetry } = await import(telemetryUrl);
const game = { scenarioJson: JSON.stringify({ map: 'thunderpeak-ridge', players: [{ client: 0 }, { bot: 'normal' }] }) };
installTelemetry(game);
const set = (patch) => { const prev = { ...state }; Object.assign(state, patch); for (const f of listeners) f(state, prev); };
set({ phase: 'setup' });
set({ phase: 'playing' });
window.dispatchEvent(new Event('rtsai:world-started'));
set({ ui: { win: 'Won' } });
const started = calls.find((c) => c.name === 'match_started'), ended = calls.find((c) => c.name === 'match_ended');
assert.equal(started.props.map, 'thunderpeak-ridge'); assert.equal(started.props.faction, 'russia');
assert.equal(ended.props.result, 'won');
assert.deepEqual([ended.props.kind, ended.props.map, ended.props.faction], ['skirmish', 'thunderpeak-ridge', 'russia'], 'match_ended carries match_started\'s map and faction');
// A mission reports its id as the map, at the start and at the end.
calls.length = 0;
game.scenarioJson = JSON.stringify({ map: 'glass-island', mission: 'glass-island-mission' });
set({ ui: null });
window.dispatchEvent(new Event('rtsai:world-started'));
set({ phase: 'setup' });
const missionEnd = calls.find((c) => c.name === 'match_ended');
assert.deepEqual([missionEnd.props.kind, missionEnd.props.result, missionEnd.props.map, missionEnd.props.faction], ['campaign', 'left', 'glass-island-mission', 'russia']);
assert.equal(calls.filter((c) => c.name === 'game_loaded').length, 0, 'game_loaded is reported once');

// Uncaught failures say what broke, where in the code and what the player was doing, with anything personal masked.
globalThis.location = new URL('https://rtsai.net/play/');
calls.length = 0;
const thrown = (error, more = {}) => Object.assign(new Event('error'), { error, message: `Uncaught ${error}`, filename: 'https://rtsai.net/play/assets/game-abc.js?private=value', lineno: 42, colno: 7, ...more });
const broken = Object.assign(new TypeError("Cannot read properties of undefined (reading 'faction')"), { stack: `TypeError: Cannot read properties of undefined (reading 'faction')
    at Qe (https://rtsai.net/play/assets/index-xd-N-37u.js:325:41200)
    at HTMLButtonElement.<anonymous> (https://rtsai.net/play/assets/index-xd-N-37u.js:9:88)` });
window.dispatchEvent(thrown(broken)); window.dispatchEvent(thrown(broken));
assert.equal(calls.length, 1, 'duplicate page errors are suppressed');
assert.deepEqual(calls[0].props, { where: 'page', message: "Cannot read properties of undefined (reading 'faction')", error: 'TypeError', code: undefined,
  at: 'index-xd-N-37u.js:325:41200', stack: 'index-xd-N-37u.js:9:88', screen: 'menu', kind: undefined, map: undefined, faction: undefined, minutes: undefined,
  mode: 'isometric', gpu: 'hardware', version: '341d2c2df05e' });
assert.deepEqual(calls[0].forAnalytics, { where: 'page', message: 'TypeError' }, 'Google Analytics gets the kind of failure only');
window.dispatchEvent(Object.assign(new Event('unhandledrejection'), { reason: { private: 'never send this object' } }));
assert.equal(calls[1].props.where, 'promise');
assert.equal(calls[1].props.message, 'Failed without an error (object)');
window.dispatchEvent(thrown(null, { message: 'ResizeObserver loop completed with undelivered notifications.' }));
assert.equal(calls.length, 2, 'a postponed layout measurement is not an error');
window.dispatchEvent(thrown(Object.assign(new Error('no stack'), { stack: undefined })));
assert.equal(calls[2].props.at, 'game-abc.js:42:7', 'without a stack, the event says where');
assert.ok(!JSON.stringify(calls).includes('private'), 'no rejected values or query strings');

const { maskText, stackPlaces } = await import(reportUrl);
for (const [text, masked] of [
  ['https://rtsai-play-cdn.pages.dev/rt-1/public/aot/a.wasm?k=1: HTTP 404', '/rt-1/public/aot/a.wasm: HTTP 404'],
  ['Failed to fetch https://example.com/u/ali?token=1.', 'Failed to fetch [link].'],
  ['No player ali.b@example.com here', 'No player [email] here'],
  ['Cannot open C:\\Users\\Ali\\battle.json', 'Cannot open [path]'],
  ['Cannot open /Users/ali/battle.json now', 'Cannot open [path] now'],
  ['Peer 192.168.1.20 left', 'Peer [ip] left'],
  ['uid P4ey9iDEiqXvtN9TDcEPjGV38WF3 refused', 'uid [id] refused'],
  ['Synchronization mismatch at frame 812', 'Synchronization mismatch at frame 812'],
  ['Unexpected token, "a player wrote this long private sentence here" is not valid JSON', 'Unexpected token, "[text]" is not valid JSON'],
]) assert.equal(maskText(text), masked);
assert.deepEqual(stackPlaces('f@https://rtsai.net/play/assets/worker-a1.js:3:14\n@https://rtsai.net/play/assets/worker-a1.js:3:90'), ['worker-a1.js:3:14', 'worker-a1.js:3:90'], 'Firefox and Safari stacks');

// The game itself stops: the match it happened in, and the engine's own methods from the runtime's report.
calls.length = 0;
game.scenarioJson = JSON.stringify({ map: 'twin-fords', players: [{ client: 0 }, { bot: 'normal' }] });
set({ phase: 'playing' });
window.dispatchEvent(new Event('rtsai:world-started'));
set({ phase: 'error', error: `Object reference not set to an instance of an object.
Error: Object reference not set
   at OpenRA.Mods.Common.Traits.Mobile.Tick(Actor self)
   at OpenRA.World.Tick()
    at abc (https://rtsai.net/play/assets/worker-a1.js:3:14)` });
const stopped = calls.find((c) => c.name === 'game_error').props;
assert.equal(stopped.message, 'Object reference not set to an instance of an object.');
assert.deepEqual([stopped.where, stopped.at, stopped.stack], ['runtime', 'OpenRA.Mods.Common.Traits.Mobile.Tick', 'OpenRA.World.Tick < worker-a1.js:3:14']);
assert.deepEqual([stopped.screen, stopped.kind, stopped.map, stopped.faction, stopped.minutes], ['match', 'skirmish', 'twin-fords', 'russia', 0], 'the match it happened in, though it has just ended');
assert.equal(calls.find((c) => c.name === 'match_ended').props.result, 'error');

// Without a configured account nothing is sent.
globalThis.__account.configured = false;
globalThis.__site.length = 0;
const { track: offline } = await import(moduleUrl('web/src/net/track.ts', (s) => s
  .replace(/import \{[^}]*\} from "\.\/account";/, `const accountsConfigured = globalThis.__account.configured;
const currentUser = async () => null, firebaseApp = async () => ({});
const siteApi = (path, body) => { globalThis.__site.push({ path, ...body }); return Promise.resolve(null); }; // ${Date.now()}`)
  .replaceAll('import.meta.env', '({})')));
offline('match_ended', { kind: 'skirmish' });
await settle();
assert.equal(globalThis.__site.length, 0);
console.log('Telemetry checks passed: the digest\'s game events go to /api/event, match_ended carries map and faction, GA stays off only when turned off, failures stay silent.');
