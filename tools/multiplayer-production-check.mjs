// Multiplayer across networks on the LIVE page (rtsai.net/play): real sign-ins, the deployed relay function, Cloudflare's
// TURN relay and the released runtime. tools/multiplayer-relay-test.mjs proves the same chain on emulators and a local
// build; this one proves what players actually get. It deploys nothing and changes nothing but a match of its own.
//
// 1. Save a signed-in player once per machine (a browser opens; sign in on rtsai.net, then the window closes itself).
//    Two different accounts are best; the sessions hold sign-in tokens, so they stay outside git:
//      node tools/multiplayer-production-check.mjs --save-session host
//      node tools/multiplayer-production-check.mjs --save-session guest
//    Or with no person at all, for a test player listed in <sessions>/accounts.json (see saveTestAccount):
//      node tools/multiplayer-production-check.mjs --save-session host --account host
// 2a. Both players on this machine, each forced onto the relay (as if both networks let nothing else through):
//      node tools/multiplayer-production-check.mjs --role both [--relay-only both|guest|none] [--seconds 60]
// 2b. Two machines on different networks (the real cross-network check): the host prints an invite, the guest joins it.
//      machine A: node tools/multiplayer-production-check.mjs --role host  [--relay-only none] [--seconds 60]
//      machine B: node tools/multiplayer-production-check.mjs --role guest --invite "<link>" [--relay-only none]
//    With --relay-only none each browser picks its own route, so the receipt shows what a real pair of networks needs.
//
// Options: --url (default https://rtsai.net/play/), --sessions <folder> (default RTSAI_MP_SESSIONS or
// ~/.rtsai-mp-check), --session <name> (default: host/guest by role), --headed, --video (each screen to <role>.mp4). Receipt and screenshots:
// artifacts/multiplayer-production/<role>/receipt.json. Exit code 0 passed, 1 failed, 2 not set up (no saved session).
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import * as H from './multiplayer-harness.mjs';

const arg = (name, fallback) => { const i = process.argv.indexOf(`--${name}`); return i > 0 ? process.argv[i + 1] : fallback; };
const flag = name => process.argv.includes(`--${name}`);
const url = arg('url', 'https://rtsai.net/play/');
const origin = new URL(url).origin;
const sessions = arg('sessions', process.env.RTSAI_MP_SESSIONS || path.join(os.homedir(), '.rtsai-mp-check'));
const sessionFile = name => path.join(sessions, `${name}.json`);
const seconds = Number(arg('seconds', 60));
const headed = flag('headed');
// --video: each player's screen filmed in real time (Chromium's screencast on its own clock) to <out>/<role>.mp4.
const video = flag('video');

if (arg('save-session')) await saveSession(arg('save-session'));
else await check(arg('role', 'both'));

/** A person signs in on the website in a real window; the page's sign-in (IndexedDB) is kept for later runs. */
async function saveSession(name) {
  fs.mkdirSync(sessions, { recursive: true });
  if (arg('account')) return saveTestAccount(name, arg('account'));
  const browser = await H.launch('chromium', { headed: true });
  const context = await browser.newContext({ viewport: { width: 1280, height: 860 } });
  const page = await context.newPage();
  await page.goto(`${origin}/signin?next=${encodeURIComponent(new URL(url).pathname)}`);
  console.log(`Sign in as the "${name}" player in the window that opened (10 minutes).`);
  // Polled with evaluate (waitForFunction takes the async check's promise as an answer and returns at once).
  let who = null;
  for (const until = Date.now() + 600000; !who && Date.now() < until; await H.sleep(1000)) who = await page.evaluate(signedInPlayer).catch(() => null);
  if (!who) throw Error(`No sign-in for "${name}" within 10 minutes`);
  await context.storageState({ path: sessionFile(name), indexedDB: true });
  console.log(`Saved ${who.email || who.uid} as "${name}" in ${sessionFile(name)} (keep it private: it signs in as that player).`);
  await browser.close();
}

/**
 * A test player signed in with no person and no password: a Firebase custom token for the account's uid, signed by the
 * project's admin service account through gcloud (needs iam.serviceAccountTokenCreator on it), traded for the player's
 * tokens over Firebase's REST API and written where the page's Firebase keeps its signed-in user.
 * <sessions>/accounts.json: { "accounts": { "<account>": { "uid": "...", "email": "...", "displayName": "..." } } }.
 * The web API key comes from RTSAI_FIREBASE_ENV or the release tool's firebase.env (VITE_FIREBASE_API_KEY).
 */
async function saveTestAccount(name, account) {
  const a = JSON.parse(fs.readFileSync(path.join(sessions, 'accounts.json'), 'utf8')).accounts?.[account];
  assert.ok(a?.uid, `no account "${account}" in ${path.join(sessions, 'accounts.json')}`);
  const envFile = process.env.RTSAI_FIREBASE_ENV || 'D:/Builds/RTSAI/play-release/firebase.env';
  const env = Object.fromEntries(fs.readFileSync(envFile, 'utf8').split(/\r?\n/).filter(l => l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1).trim()]));
  const apiKey = env.VITE_FIREBASE_API_KEY, project = env.VITE_FIREBASE_PROJECT_ID || 'rtsai-net';
  const signer = arg('signer', `firebase-adminsdk-fbsvc@${project}.iam.gserviceaccount.com`);
  const now = Math.floor(Date.now() / 1000), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'rtsai-mp-'));
  try {
    fs.writeFileSync(path.join(tmp, 'claims.json'), JSON.stringify({ iss: signer, sub: signer, uid: a.uid, iat: now, exp: now + 3000,
      aud: 'https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit' }));
    execFileSync('gcloud', ['iam', 'service-accounts', 'sign-jwt', path.join(tmp, 'claims.json'), path.join(tmp, 'token.jwt'), `--iam-account=${signer}`, `--project=${project}`, '--quiet'], { stdio: ['ignore', 'ignore', 'inherit'], shell: process.platform === 'win32' });
    const token = fs.readFileSync(path.join(tmp, 'token.jwt'), 'utf8').trim();
    const t = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=${apiKey}`, { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token, returnSecureToken: true }) }).then(r => r.json());
    assert.ok(t.idToken, `Firebase refused the custom token: ${t.error?.message}`);
    const user = { uid: a.uid, email: a.email ?? null, emailVerified: true, displayName: a.displayName ?? null, isAnonymous: false, photoURL: null, phoneNumber: null,
      tenantId: null, providerData: [], stsTokenManager: { refreshToken: t.refreshToken, accessToken: t.idToken, expirationTime: Date.now() + Number(t.expiresIn) * 1000 },
      createdAt: String(Date.now()), lastLoginAt: String(Date.now()), apiKey, appName: '[DEFAULT]' };
    const browser = await H.launch('chromium', { headed });
    const context = await browser.newContext({ viewport: { width: 1280, height: 860 } });
    const page = await context.newPage();
    await page.goto(`${origin}/signin`);
    await page.evaluate(async ({ key, value }) => {
      const db = await new Promise((ok, no) => { const q = indexedDB.open('firebaseLocalStorageDb', 1); q.onupgradeneeded = () => q.result.objectStoreNames.contains('firebaseLocalStorage') || q.result.createObjectStore('firebaseLocalStorage', { keyPath: 'fbase_key' }); q.onsuccess = () => ok(q.result); q.onerror = no; });
      await new Promise((ok, no) => { const tx = db.transaction('firebaseLocalStorage', 'readwrite'); tx.objectStore('firebaseLocalStorage').put({ fbase_key: key, value }); tx.oncomplete = ok; tx.onerror = no; });
      db.close();
    }, { key: `firebase:authUser:${apiKey}:[DEFAULT]`, value: user });
    await page.goto(url);
    let who = null;
    for (const until = Date.now() + 60000; !who && Date.now() < until; await H.sleep(1000)) who = await page.evaluate(signedInPlayer).catch(() => null);
    assert.ok(who?.uid === a.uid, `the page did not keep the test player's sign-in`);
    await context.storageState({ path: sessionFile(name), indexedDB: true });
    console.log(`Saved test player "${account}" (${a.uid.slice(0, 6)}…) as "${name}" in ${sessionFile(name)}.`);
    await browser.close();
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

/** In the page: the signed-in, non-anonymous player in Firebase's own store, or null. */
async function signedInPlayer() {
  if (!indexedDB.databases || !(await indexedDB.databases()).some(d => d.name === 'firebaseLocalStorageDb')) return null;
  const db = await new Promise((ok, no) => { const q = indexedDB.open('firebaseLocalStorageDb'); q.onsuccess = () => ok(q.result); q.onerror = no; });
  if (!db.objectStoreNames.contains('firebaseLocalStorage')) return null;
  const rows = await new Promise(ok => { const q = db.transaction('firebaseLocalStorage').objectStore('firebaseLocalStorage').getAll(); q.onsuccess = () => ok(q.result); q.onerror = () => ok([]); });
  const user = rows.map(r => r.value).find(v => v?.uid && !v.isAnonymous);
  return user ? { uid: user.uid, email: user.email ?? '' } : null;
}

async function check(role) {
  assert.ok(['both', 'host', 'guest'].includes(role), `--role both|host|guest, not ${role}`);
  const relayOnly = arg('relay-only', role === 'both' ? 'both' : 'none');
  const out = `artifacts/multiplayer-production/${role}`;
  fs.mkdirSync(out, { recursive: true });
  const roles = role === 'both' ? ['host', 'guest'] : [role];
  const names = Object.fromEntries(roles.map(r => [r, role === 'both' ? arg(`${r}-session`, r) : arg('session', r)]));
  const missing = roles.filter(r => !fs.existsSync(sessionFile(names[r])));
  if (missing.length) {
    console.log(`No saved sign-in for ${missing.map(r => `"${names[r]}"`).join(' and ')}: run --save-session ${names[missing[0]]} first.`);
    process.exitCode = 2;
    return;
  }

  const receipt = { page: url, role, relayOnly, machine: os.hostname(), at: new Date().toISOString(), checks: {}, players: {} };
  const pass = (name, value = true) => { receipt.checks[name] = value; console.log(`PASS ${name}${value === true ? '' : ' ' + JSON.stringify(value)}`); };
  const browser = await H.launch('chromium', { headed });
  const players = [];
  try {
    for (const r of roles) {
      const forced = relayOnly === 'both' || relayOnly === r;
      const player = await H.openPlayer(browser, { name: r, hostRoutesOnly: false, net: { relayOnly: forced }, storageState: sessionFile(names[r]), timeout: 120000 });
      player.role = r; player.relayAnswers = [];
      if (video) await record(player, `${out}/${r}.mp4`);
      // The page's own call to the relay function: its status says whether the live function handed out credentials.
      player.page.on('response', response => { if (new URL(response.url()).pathname.endsWith('/relay') &&response.request().method() === 'POST') player.relayAnswers.push(response.status()); });
      players.push(player);
      await player.page.goto(url);
    }
    for (const p of players) {
      const who = await p.page.evaluate(signedInPlayer);
      assert.ok(who, `${p.role}: the saved sign-in for "${names[p.role]}" has expired; run --save-session ${names[p.role]} again`);
      receipt.players[p.role] = { account: who.uid.slice(0, 6) + '…', relayOnly: relayOnly === 'both' || relayOnly === p.role };
    }
    if (players.length === 2) assert.notEqual(receipt.players.host.account, receipt.players.guest.account, 'host and guest need two different accounts');
    await Promise.all(players.map(p => H.atMenu(p)));
    pass('signedInAtMenu', players.map(p => p.role));

    const host = players.find(p => p.role === 'host'), guest = players.find(p => p.role === 'guest');
    let invite = arg('invite');
    if (host) {
      invite = (await H.createMatch(host)).link;
      pass('matchCreated', { invite });
      if (!guest) console.log(`\nINVITE ${invite}\nOn the other machine: node tools/multiplayer-production-check.mjs --role guest --invite "${invite}"\nWaiting up to 10 minutes for the guest to join and be ready…\n`);
    }
    const asked = Date.now();
    if (guest) {
      assert.ok(invite, '--invite "<link>" is needed for --role guest');
      await H.joinMatch(guest, invite);
      pass('guestInLobby', { seconds: +((Date.now() - asked) / 1000).toFixed(1) });
      await H.ready(guest);
    }
    if (host) {
      if (!guest) await host.page.getByRole('button', { name: 'Start match', exact: true }).and(host.page.locator(':enabled')).waitFor({ timeout: 600000 });
      await H.startMatch(host, players);
    } else {
      await guest.page.waitForFunction(() => ['playing', 'error'].includes(window.store.getState().phase), null, { timeout: 600000 });
      assert.equal(await guest.page.evaluate(() => window.store.getState().phase), 'playing', 'the host started the match');
    }
    await H.reachFrame(players, 50);
    pass('matchRunning');

    const started = Date.now(), before = await Promise.all(players.map(H.lineBytes));
    await H.sleep(seconds * 1000);
    const report = await H.syncReport(players, { sinceMs: (seconds - 5) * 1000 });
    const after = await Promise.all(players.map(H.lineBytes)), took = (Date.now() - started) / 1000;
    for (const [i, p] of players.entries()) {
      const routes = await H.lineRoutes(p);
      Object.assign(receipt.players[p.role], {
        relayFunction: p.relayAnswers, framesPerSecond: report.speed[i], lastFrame: report.frames[i],
        routes: routes.map(x => `${x.local}->${x.remote}${x.relayProtocol ? ` (${x.relayProtocol})` : ''} ${x.protocol ?? ''}`.trim()),
        kBps: { sent: +((after[i].sent - before[i].sent) / took / 1000).toFixed(1), received: +((after[i].received - before[i].received) / took / 1000).toFixed(1) },
      });
      await p.page.screenshot({ path: `${out}/${p.role}-match.png` });
    }
    assert.deepEqual(report.errors.flat(), [], 'no engine errors');
    if (players.length === 2) { assert.equal(report.mismatch, null, 'every compared frame in step'); receipt.comparedFrames = report.compared; }
    assert.ok(Math.min(...report.speed) >= 22, `full speed (25 frames a second): ${report.speed}`);
    pass('fullSpeedInStep', { framesPerSecond: report.speed, comparedFrames: report.compared });

    for (const p of players) {
      // A signed-in player's page asks the live relay function; 200 means Cloudflare credentials came back.
      assert.ok(p.relayAnswers.includes(200), `${p.role}: the live relay function answered ${JSON.stringify(p.relayAnswers)}`);
      const r = receipt.players[p.role];
      if (r.relayOnly) assert.ok(r.routes.some(x => x.startsWith('relay->')), `${p.role} is forced onto the relay: ${r.routes}`);
    }
    pass('liveRelayFunctionGaveCredentials');
    const relayed = players.filter(p => receipt.players[p.role].routes.some(x => x.includes('relay')));
    pass('route', relayed.length ? `relayed (${relayed.map(p => p.role)})` : 'direct');

    // The players' own screens: Connection details, as a player would open it.
    for (const p of players) {
      const bar = p.page.getByRole('region', { name: 'Multiplayer controls' });
      await bar.getByRole('button', { name: 'Connection details' }).click().catch(() => {});
      await H.sleep(500);
      await p.page.screenshot({ path: `${out}/${p.role}-connection-details.png` });
    }
    assert.deepEqual(players.flatMap(p => p.pageErrors), []);
    receipt.status = 'passed';
  } catch (error) {
    receipt.status = 'failed'; receipt.error = String(error?.stack || error);
    receipt.pages = await H.diagnose(players.filter(p => !p.page.isClosed()), out).catch(e => String(e));
    for (const p of players) receipt.players[p.role] = { ...receipt.players[p.role], relayFunction: p.relayAnswers };
    process.exitCode = 1;
  } finally {
    receipt.errors = players.flatMap(p => p.pageErrors);
    for (const p of players) if (p.stopRecording) { await p.stopRecording().catch(() => {}); receipt.players[p.role] = { ...receipt.players[p.role], video: p.video }; }
    console.log(JSON.stringify(receipt, null, 2));
    fs.writeFileSync(`${out}/receipt.json`, JSON.stringify(receipt, null, 2));
    // Leave the match like a player (back to the menu ends it for the other side), then close.
    await browser.close();
  }
}

/** A page filmed to H.264 at 20 frames a second: each frame shows the latest screencast picture at its own time. */
async function record(p, file) {
  const FPS = 20;
  const encoder = spawn('ffmpeg', ['-y', '-v', 'error', '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'mjpeg', '-i', '-',
    '-vf', 'scale=trunc(iw/2)*2:trunc(ih/2)*2', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', file], { stdio: ['pipe', 'inherit', 'inherit'] });
  encoder.stdin.on('error', () => {});
  let first = 0, last = null, written = 0, on = true;
  const picture = (jpeg, at) => {
    if (!on) return;
    if (!first) first = at;
    for (const due = Math.floor((at - first) / 1000 * FPS); written < due && last; written++) encoder.stdin.write(last);
    if (jpeg) last = jpeg;
  };
  const cdp = await p.context.newCDPSession(p.page);
  cdp.on('Page.screencastFrame', f => { picture(Buffer.from(f.data, 'base64'), f.metadata.timestamp * 1000); cdp.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {}); });
  await cdp.send('Page.startScreencast', { format: 'jpeg', quality: 80, everyNthFrame: 2 });
  p.video = file;
  p.stopRecording = async () => {
    await cdp.send('Page.stopScreencast').catch(() => {});
    picture(null, Date.now()); if (last) encoder.stdin.write(last);
    on = false;
    await new Promise(resolve => { encoder.on('close', resolve); encoder.stdin.end(); });
  };
}
