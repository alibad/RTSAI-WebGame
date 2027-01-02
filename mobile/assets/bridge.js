// The phone app's link to the game page: hides the web HUD during a match (the app draws its own controls), sends
// the app what its command wheel needs (money, power, production, selection, powers) and carries its commands to the
// engine through the same calls the web HUD makes (game.command, game.setMode, game.group). The battlefield's own
// touch controls (web/src/touch.ts: tap, box, pinch, long-press) keep working underneath.
// Injected by lib/game_view.dart; reports through the RtsaiUi channel; the app calls window.__rtsaiUi.run({...}).
(() => {
  if (window.__rtsaiUi) return;
  // WebKit keeps its own audio session for the page, which the ringer switch mutes whatever the app asks for
  // (AppDelegate.swift). Ask for sound as a video player does: heard with the phone on silent.
  const session = (type) => { try { if (navigator.audioSession) navigator.audioSession.type = type; } catch (e) { /* older iOS */ } };
  session('playback');
  // That session cannot record, so a feedback voice note switches it for as long as the microphone is on.
  // Dictation (web/src/ui/feedback/useFeedbackDictation.tsx) leaves the phone in call mode: ask for the game's sound
  // again when the report closes. WebKit ignores a type it already has, hence the step through 'auto'.
  let reporting = false;
  const soundAfterReport = (open) => { if (reporting && !open) { session('auto'); session('playback'); } reporting = open; return open; };
  // Patched on the prototype: WebKit drops a patch on navigator.mediaDevices itself when it collects that wrapper.
  const mics = window.MediaDevices?.prototype;
  if (mics?.getUserMedia) {
    const ask = mics.getUserMedia;
    mics.getUserMedia = async function (c) {
      if (c?.audio) session('play-and-record');
      try {
        const stream = await ask.call(this, c);
        for (const track of stream.getAudioTracks()) {
          const stop = track.stop.bind(track);
          track.stop = () => { stop(); session('playback'); };
        }
        return stream;
      } catch (e) { session('playback'); throw e; }
    };
  }
  const post = (m) => { try { RtsaiUi.postMessage(JSON.stringify(m)); } catch (e) { /* not in the app */ } };
  const sentIcons = new Set();

  // The page does not know about the phone's camera cutout: ask for the safe area, and keep a mission's debrief and its
  // results (the only page panels drawn over a battle here) clear of the cutout and of each other.
  const page = () => {
    const view = document.querySelector('meta[name=viewport]');
    if (view && !view.content.includes('viewport-fit')) view.content += ', viewport-fit=cover';
    const css = document.createElement('style');
    css.textContent = `@media (max-height: 599px) and (min-width: 700px) {
      .mh-stack { left: max(12px, env(safe-area-inset-left)) !important; }
      .oc-root.has-mission { padding-left: calc(max(12px, env(safe-area-inset-left)) + 332px) !important; }
      .oc-root.has-mission .oc-tiles { grid-template-columns: 1fr 1fr !important; }
      .oc-root.has-mission .oc-board { display: none !important; }
      .oc-root button { min-height: 46px; }
    }
    /* The app's own menus cover the page's before a match and while one loads: do not draw the page's underneath. Their
       full-screen moving, filtered pictures cost memory iOS counts against the page, just as a match ends. */
    html[data-app-menu] #root > div > :not(canvas) { display: none !important; }
    /* The result screen's turning rays (1400 points square, so about 70 MB at 3x, and a mask as big) and its full-screen
       blur came just as a match ends, when the page is at its largest: +0.23 GB on an iPhone 17 Pro Max. */
    .oc-rays { display: none !important; }
    .oc-backdrop { -webkit-backdrop-filter: none !important; backdrop-filter: none !important; }`;
    document.head.append(css);
  };
  if (document.head) page(); else addEventListener('DOMContentLoaded', page);
  let last = '';

  // The minimap: the radar the web HUD draws (web/src/ui/Minimap.tsx), cropped to the playable bounds and sent as a
  // small PNG when the terrain, blips or shroud change (at most once a second). The camera frame travels with the state
  // in 0..1 of that picture; the app's taps come back as 0..1 too.
  const mini = { terrain: null, blips: null, shroud: null, at: -Infinity };
  const miniGeo = (info) => {
    const [L, T, R, B] = info.mapBounds;
    const iso = info.gridType !== 'Rectangular';
    return {
      iso, sx: iso ? 2 * L : L, sw: iso ? 2 * (R - L) + 1 : R - L, sy: T, sh: B - T,
      ox: info.cellOrigin[0], oy: info.cellOrigin[1],
      hw: info.tileSize[0] / (iso ? 2 : 1), hh: info.tileSize[1] / (iso ? 2 : 1),
    };
  };
  const toUnit = (g, wx, wy) => [((wx - g.ox) / g.hw + (g.iso ? 1 : 0.5) - g.sx) / g.sw, ((wy - g.oy) / g.hh + 0.5 - g.sy) / g.sh];
  const toWorld = (g, nx, ny) => [g.ox + (nx * g.sw + g.sx - (g.iso ? 1 : 0.5)) * g.hw, g.oy + (ny * g.sh + g.sy - 0.5) * g.hh];
  const r3 = (v) => Math.round(v * 1000) / 1000;

  const sendMinimap = (info) => {
    const radar = window.game?.radar;
    if (!radar?.terrain || !info?.mapBounds) return;
    if (radar.terrain === mini.terrain && radar.blips === mini.blips && radar.shroud === mini.shroud) return;
    const now = performance.now();
    if (now - mini.at < 1000) return;
    Object.assign(mini, { terrain: radar.terrain, blips: radar.blips, shroud: radar.shroud, at: now });
    const g = miniGeo(info), W = radar.width, iso = g.iso;
    const img = new ImageData(new Uint8ClampedArray(radar.terrain.data), W, radar.height);
    const px = img.data;
    const b = radar.blips;
    for (let i = 0; i + 2 < b.length; i += 3) {
      const u = b[i], v = b[i + 1], argb = b[i + 2] >>> 0;
      const x = iso ? 2 * u + (v & 1) : u;
      for (const xx of (iso ? [x, x + 1] : [x])) {
        const o = (v * W + xx) * 4;
        if (o < 0 || o + 3 >= px.length) continue;
        px[o] = (argb >> 16) & 255; px[o + 1] = (argb >> 8) & 255; px[o + 2] = argb & 255; px[o + 3] = 255;
      }
    }
    const sh = radar.shroud;
    if (sh) {
      for (let v = 0; v < radar.height; v++)
        for (let u = 0; u < radar.cols; u++) {
          const s = sh[v * radar.cols + u];
          if (s === 2) continue;
          const x = iso ? 2 * u + (v & 1) : u;
          for (const xx of (iso ? [x, x + 1] : [x])) {
            const o = (v * W + xx) * 4;
            if (o < 0 || o + 3 >= px.length) continue;
            if (s === 0) { px[o] = px[o + 1] = px[o + 2] = 0; } else { px[o] >>= 1; px[o + 1] >>= 1; px[o + 2] >>= 1; }
          }
        }
    }
    const full = document.createElement('canvas');
    full.width = W; full.height = radar.height;
    full.getContext('2d').putImageData(img, 0, 0);
    const k = Math.max(1, Math.floor(256 / Math.max(g.sw, g.sh)));
    const out = document.createElement('canvas');
    out.width = g.sw * k; out.height = g.sh * k;
    const ctx = out.getContext('2d');
    ctx.imageSmoothingEnabled = false;
    ctx.drawImage(full, g.sx, g.sy, g.sw, g.sh, 0, 0, out.width, out.height);
    post({ type: 'minimap', data: out.toDataURL('image/png').split(',')[1] ?? '', aspect: g.sw / g.sh });
  };

  const iconData = async (key, url) => {
    try {
      const blob = await (await fetch(url)).blob();
      const data = await new Promise((resolve, reject) => {
        const r = new FileReader();
        r.onload = () => resolve(String(r.result).split(',')[1] ?? '');
        r.onerror = reject;
        r.readAsDataURL(blob);
      });
      post({ type: 'icon', key, data });
    } catch (e) { sentIcons.delete(key); }
  };

  // Setting where a building's new units gather: armed from its menu, the next tap on the battlefield is the spot (the
  // page orders the selected building there, web/src/touch.ts), and then the building is let go.
  let rally = '', press = null;
  const selectedIds = () => (window.store?.getState().ui?.selection ?? []).map((a) => a.id).join();
  addEventListener('pointerdown', (e) => { press = rally && e.isPrimary ? { x: e.clientX, y: e.clientY } : null; }, true);
  addEventListener('pointerup', (e) => {
    if (!rally || !press || !e.isPrimary || Math.hypot(e.clientX - press.x, e.clientY - press.y) > 10) return;
    const ids = rally;
    setTimeout(() => { if (rally === ids && selectedIds() === ids) { rally = ''; window.game?.select([]); } }, 300);
  }, true);

  const snapshot = () => {
    const s = window.store?.getState();
    if (!s) return null;
    const ui = s.ui;
    // The app's controls are for a match being fought. When it is decided the page takes over again: its result screen,
    // and for a mission the debrief, the saved campaign progress and the next chapter (web/src/ui/Outcome.tsx,
    // Missions.tsx) live in the HUD this hides. So do the controls of a replay and of the battle simulator.
    const over = ui?.win === 'Won' || ui?.win === 'Lost';
    const playing = s.phase === 'playing' && !over && !window.game?.sandboxMatch && !window.game?.replayMatch;
    if (window.game && playing !== s.uiHidden) s.set({ uiHidden: playing });
    // The page's own Feedback launcher gives way to the app's buttons (web/src/App.tsx).
    if (!s.appShell) s.set({ appShell: true });
    // Placing a building is a drag in the app: its outline follows the finger (web/src/touch.ts). The website keeps tap.
    if (window.game) window.game.touchPlaceDrag = true;
    // The page keeps a column free for its sidebar (web/src/App.tsx sizes the canvas by --sidebar-w) even while its HUD
    // is hidden: give that column to the battlefield during a match.
    const root = document.documentElement.style;
    if (playing) root.setProperty('--sidebar-w', '0px'); else root.removeProperty('--sidebar-w');
    const label = (name) => s.actorLabels?.[name] ?? name;
    const queues = (ui?.queues ?? []).map((q) => ({
      type: q.type, enabled: q.enabled,
      items: q.items.map((i) => ({ name: i.name, progress: Math.round(i.progress * 100) / 100, paused: i.paused, done: i.done })),
    }));
    const catalog = (s.catalog ?? []).map((c) => ({
      type: c.type,
      items: c.items.map((i) => ({ name: i.name, label: i.label || label(i.name), cost: i.cost, buildable: i.buildable, building: i.building, power: i.power, requires: (i.requires ?? []).map(label) })),
    }));
    // What is selected, by type. A building also says what it offers (its menu, lib/hud/wheel_tree.dart).
    const kinds = {}, actors = window.game?.client?.cur?.actorById;
    for (const a of ui?.selection ?? []) {
      if (!a.own) continue;
      const flags = actors?.get(a.id)?.flags ?? 0; // web/src/sim/protocol.ts: 8 building, 128 being repaired
      const k = (kinds[a.type] ??= { type: a.type, label: label(a.type), n: 0, ids: [], building: (flags & 8) !== 0, hp: 0, maxHp: 0,
        repairing: false, produces: a.produces ?? [], canPrimary: !!a.canPrimary, primary: !!a.primary, rally: !!a.rally });
      k.n++; k.ids.push(a.id); k.hp += a.hp; k.maxHp += a.maxHp; if (flags & 128) k.repairing = true;
    }
    const selection = Object.values(kinds).map(({ hp, maxHp, ...k }) => ({ ...k, health: maxHp ? Math.round(100 * hp / maxHp) : 100 }));
    if (rally && rally !== selectedIds()) rally = '';
    let view = null;
    if (playing && window.game && s.info?.mapBounds) {
      const g = miniGeo(s.info);
      const [x0, y0, x1, y1] = window.game.viewRect();
      view = [...toUnit(g, x0, y0), ...toUnit(g, x1, y1)].map(r3);
    }
    const mission = ui?.mission?.objectives ?? [];
    // The co-commander (web/src/ui/CoCommander.tsx): its latest line, the threat, and an order it waits on.
    let cc = null;
    const g = window.game;
    if (playing && g?.cc && s.cc?.enabled && s.ccAvailable && !g.sandboxMatch && !g.replayMatch) {
      const c = s.cc, hud = ui?.companion;
      const lastLine = [...c.feed].reverse().find((f) => f.kind !== 'proposal');
      const pending = g.cc.pending?.() ?? c.feed.find((f) => f.state === 'applying');
      const threat = c.mode === 'browser' ? c.browserThreat : hud?.threat;
      cc = {
        state: c.thinking || hud?.state?.startsWith('thinking') ? 'thinking' : c.error || hud?.state === 'error' ? 'error' : c.linked && c.running ? 'ready' : 'offline',
        line: c.thinking ? 'Thinking…' : c.error || (lastLine?.text ?? (hud?.message?.replace(/^AI\s*•\s*/, '') || 'Watching the battlefield for useful tips.')),
        threat: threat ? { level: threat.level ?? 'calm', score: threat.score ?? 0 } : null,
        pending: pending ? { id: pending.id, text: pending.text, applying: pending.state === 'applying' } : null,
        canAsk: !!c.linked && !s.paused && !c.thinking,
        uncertain: !!c.uncertainProposalId,
      };
    }
    return {
      type: 'state', phase: s.phase === 'playing' && !playing ? 'page' : s.phase, paused: s.paused, win: ui?.win ?? '',
      cash: (ui?.cash ?? 0) + (ui?.storage ?? 0), power: ui?.power ?? null, mode: ui?.mode ?? '',
      queues, catalog,
      selection, rally: !!rally,
      commands: ui?.commands ?? {}, stances: ui?.stances ?? [],
      powers: (ui?.supportPowers ?? []).map((p) => ({ key: p.key, name: p.name, ready: p.ready, active: p.active, charge: p.total ? 1 - p.remaining / p.total : 1 })),
      groups: ui?.groups ?? [],
      objectives: mission.filter((o) => o.status === 'active' && !o.secondary).map((o) => o.text).slice(0, 3),
      goals: mission.map((o) => ({ text: o.text, status: o.status, secondary: !!o.secondary, progress: o.progress ?? '' })),
      radar: !!ui?.radar, view, cc, prefs: prefs(s), feedback: soundAfterReport(!!s.feedbackOpen), report: s.feedbackReport ?? '',
    };
  };


  // The player's settings (web/src/preferences.ts, the same ones the website's Settings dialog changes).
  const prefs = (s) => {
    const p = window.rtsai?.preferences;
    if (!p) return null;
    return { master: p.master, effects: p.effects, music: p.music, voice: p.voice,
      assist: s.cc?.enabled ? (s.cc.auto ? 'auto' : 'suggest') : 'off' };
  };

  // The app's own menus before a match (lib/menu): what they offer comes from the page's setup (nations, maps,
  // opponents), its campaign (window.rtsai, App.tsx) and the player's saved progress, sent when it changes. Map pictures
  // go once each, when the page has drawn them.
  let lastMenu = '';
  const sentPreviews = new Set();
  const completed = () => { try { return JSON.parse(localStorage.getItem('rtsai.missions.completed') ?? '{}'); } catch (e) { return {}; } };
  const menuSnapshot = (s) => {
    const setup = s.setup;
    if (!setup) return null;
    const app = window.rtsai ?? {};
    const ids = (setup.missions ?? []).map((m) => m.id);
    const done = completed();
    const story = app.campaign;
    const mission = (id) => (setup.missions ?? []).find((m) => m.id === id);
    const chapter = (id) => {
      const m = mission(id), c = story?.chapters?.[id];
      if (!m && !c) return null;
      return { id, title: c?.title ?? m?.title ?? id, location: c?.location ?? '', intro: c?.intro ?? m?.briefing ?? '',
        faction: m?.faction ?? '', done: !!done[id], playable: app.launchable ? app.launchable(id, ids) : !!m };
    };
    const arcs = story ? story.arcs.map((a) => ({ title: a.title, act: a.act ?? '', chapters: a.missions.map(chapter).filter(Boolean) })) : [];
    const inArcs = new Set(arcs.flatMap((a) => a.chapters.map((c) => c.id)));
    const loose = ids.filter((id) => !inArcs.has(id)).map(chapter).filter((c) => c && c.playable);
    if (loose.length) arcs.push({ title: 'Operations', act: '', chapters: loose });
    return {
      type: 'menu', classic: setup.modId === 'rtsai-classic-core',
      factions: setup.factions.filter((f) => !f.random).map((f) => ({ id: f.id, name: f.name, side: f.side ?? '', description: f.description ?? '' })),
      maps: (setup.maps ?? []).filter((m) => (m.slots?.length ?? 0) >= 2 && !/\bTest:/.test(m.title ?? '')).map((m) => ({ id: m.id, title: m.title, players: m.players })),
      bots: (setup.bots ?? []).map((b) => ({ type: b.type, name: b.name })),
      firstBattle: !!(app.firstBattleOffered && app.firstBattleOffered(setup)),
      // A page built before window.rtsai existed: the missions it knows, in its order, with their own briefings.
      campaign: story ? { title: story.title ?? 'Campaign', arcs } : (ids.length ? { title: 'Campaign', arcs: [{ title: 'Operations', act: '', chapters: ids.map(chapter).filter(Boolean) }] } : null),
      prepared: s.preparedMap ?? '', artReady: (s.sheets?.uploaded ?? 0) >= (s.sheets?.total ?? 0),
      mapError: s.preparedMap ? (s.mapErrors?.[s.preparedMap] ?? '') : '',
    };
  };
  const sendPreviews = (s) => {
    for (const [id, url] of Object.entries(s.previews ?? {})) {
      if (!url || sentPreviews.has(id)) continue;
      sentPreviews.add(id);
      fetch(url).then((r) => r.blob()).then((blob) => new Promise((resolve, reject) => {
        const r = new FileReader();
        r.onload = () => resolve(String(r.result).split(',')[1] ?? '');
        r.onerror = reject;
        r.readAsDataURL(blob);
      })).then((data) => post({ type: 'preview', id, data })).catch(() => sentPreviews.delete(id));
    }
  };
  const optionDefaults = (setup) => Object.fromEntries((setup.options ?? []).map((o) => [o.id, o.default]));

  const tick = () => {
    const snap = snapshot();
    if (snap) {
      document.documentElement.toggleAttribute('data-app-menu', ['boot', 'setup', 'loading'].includes(snap.phase));
      const text = JSON.stringify(snap);
      if (text !== last) { last = text; post(snap); }
      if (snap.phase === 'playing') sendMinimap(window.store.getState().info);
      const st = window.store.getState();
      if (snap.phase === 'setup' || snap.phase === 'loading') {
        const m = menuSnapshot(st);
        if (m) { const t = JSON.stringify(m); if (t !== lastMenu) { lastMenu = t; post(m); } }
        sendPreviews(st);
      }
      const icons = window.store.getState().icons ?? {};
      const wanted = [...snap.catalog.flatMap((c) => c.items.map((i) => i.name)), ...snap.powers.map((p) => `$power:${p.key}`)];
      for (const key of wanted) if (icons[key] && !sentIcons.has(key)) { sentIcons.add(key); iconData(key, icons[key]); }
    }
    setTimeout(tick, 200);
  };

  window.__rtsaiUi = {
    run(c) {
      const g = window.game;
      if (!g) return;
      // The app's own controls are touches the page never sees, so they never unlock its sound the way a tap on the
      // battlefield does (web/src/audio.ts): resume it on every command from the app, unless the match is paused.
      try {
        const ctx = g.audio?.context?.();
        const st = window.store?.getState();
        if (ctx && ctx.state !== 'running' && !(st?.phase === 'playing' && st?.paused)) ctx.resume().catch(() => {});
      } catch (e) { /* no Web Audio */ }
      switch (c.do) {
        case 'produce': g.command({ cmd: 'produce', queue: c.queue, item: c.item, count: c.count ?? 1 }); break;
        case 'hold': g.command({ cmd: 'hold', queue: c.queue, item: c.item, count: c.count ?? 1 }); break;
        case 'power': g.command({ cmd: 'supportpower', key: c.key }); break;
        case 'command': g.command({ cmd: c.cmd, ...(c.stance ? { stance: c.stance } : {}) }); break;
        case 'mode': g.setMode(c.mode); break;
        case 'cancelMode': g.command({ cmd: 'mode', mode: 'none' }); break;
        case 'deselect': rally = ''; g.select([]); break;
        case 'repairSelected': g.command({ cmd: 'repair-selected' }); break;
        case 'sellSelected': g.command({ cmd: 'sell-selected' }); break;
        case 'primary': g.command({ cmd: 'primary' }); break;
        case 'rally': rally = selectedIds(); break;
        case 'selectAll': g.selectHotkey?.('selectall', true); break;
        case 'selectOnScreen': g.selectHotkey?.('selectall', false); break;
        case 'group': g.group(c.index, c.action); break;
        case 'lookAt': case 'orderAt': {
          const info = window.store.getState().info;
          if (!info?.mapBounds) break;
          const [wx, wy] = toWorld(miniGeo(info), c.x, c.y);
          if (c.do === 'lookAt') g.lookAt(wx, wy); else g.orderAt(wx, wy);
          break;
        }
        case 'ccAsk': g.cc?.ask('What should I do next?'); break;
        case 'ccDecide': {
          const item = window.store.getState().cc?.feed?.find((f) => f.id === c.id);
          if (item) g.cc.decide(item, !!c.accept);
          break;
        }
        case 'ccChecked': g.cc?.acknowledgeOutcome(); break;
        case 'preview': g.preview(c.map); break;
        case 'prepare': {
          if (c.factions) g.wantFactions(c.factions, c.factions[0]);
          g.prepare(c.map);
          break;
        }
        case 'startSkirmish': {
          const setup = window.store.getState().setup;
          const map = setup?.maps.find((m) => m.id === c.map);
          if (!map) break;
          const colors = ['2A6FDB', 'FF4848', 'F5B400', '3FB950', 'B25BFF', 'FF8A3D', '35C4D0', 'E85D9A'];
          const players = [{ slot: map.slots[0], faction: c.faction, color: colors[0] },
            ...(c.opponents ?? []).slice(0, map.slots.length - 1).map((o, i) => ({ slot: map.slots[i + 1], faction: o.faction, bot: o.bot, color: colors[i + 1], doctrine: 'standard' }))];
          g.start(JSON.stringify({ map: map.id, seed: Math.floor(Math.random() * 1e9), players,
            options: { ...optionDefaults(setup), cheats: 'False', 'rtsai-cocommander': 'True' } }));
          break;
        }
        case 'startMission': {
          const m = window.store.getState().setup?.missions?.find((x) => x.id === c.id);
          if (!m) break;
          try { sessionStorage.setItem('rtsai.campaign.next', m.id); } catch (e) { /* private mode */ }
          g.start(JSON.stringify({ map: m.id, mission: m.id, seed: 2026,
            players: [{ slot: m.slot, faction: m.faction, color: '2A6FDB' }],
            options: { difficulty: c.difficulty ?? 'normal', startingcash: '10000', fog: 'True', explored: 'False' } }));
          break;
        }
        case 'prepareMission': {
          const m = window.store.getState().setup?.missions?.find((x) => x.id === c.id);
          if (!m) break;
          g.wantFactions(null, m.faction); g.preview(m.id); g.prepare(m.id);
          break;
        }
        case 'firstBattle': {
          const setup = window.store.getState().setup;
          const sc = setup && window.rtsai?.firstBattleScenario?.(setup);
          if (sc) { g.cc?.setEnabled?.(true); g.start(JSON.stringify(sc)); }
          break;
        }
        case 'pause': g.setPaused(c.on ?? !window.store.getState().paused); break;
        case 'quit': g.quit(); break;
        // The game's own feedback (web/src/ui/Feedback.tsx): a screenshot of this screen (c.shot, taken by the app with
        // its own controls on it), markup, voice, files, sent to the team's inbox with the player's account. The app
        // steps its controls aside while it is open.
        case 'feedback': {
          const shot = c.shot && new Blob([Uint8Array.from(atob(c.shot), (ch) => ch.charCodeAt(0))], { type: 'image/jpeg' });
          window.rtsai?.openFeedback?.(shot || undefined);
          break;
        }
        case 'retryFeedback': window.rtsai?.retryFeedback?.(); break;
        case 'setPref': {
          if (!['master', 'effects', 'music', 'voice'].includes(c.key)) break;
          window.rtsai?.savePreferences?.({ [c.key]: Math.max(0, Math.min(1, Number(c.value) || 0)) });
          g.audio?.applyVolumes?.();
          break;
        }
        case 'setAssist': {
          // As the website's Settings dialog does (web/src/ui/GameSettings.tsx).
          g.cc?.setAuto?.(c.value === 'auto');
          g.setCoCommander?.(c.value !== 'off');
          break;
        }
      }
    },
  };
  tick();
  post({ type: 'ready' });
})();
