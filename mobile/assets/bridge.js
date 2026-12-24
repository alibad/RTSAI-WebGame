// The phone app's link to the game page: hides the web HUD during a match (the app draws its own controls), sends
// the app what its command wheel needs (money, power, production, selection, powers) and carries its commands to the
// engine through the same calls the web HUD makes (game.command, game.setMode, game.group). The battlefield's own
// touch controls (web/src/touch.ts: tap, box, pinch, long-press) keep working underneath.
// Injected by lib/game_view.dart; reports through the RtsaiUi channel; the app calls window.__rtsaiUi.run({...}).
(() => {
  if (window.__rtsaiUi) return;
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
    }`;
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
    const kinds = {};
    for (const a of ui?.selection ?? []) if (a.own) kinds[a.type] = (kinds[a.type] ?? 0) + 1;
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
      selection: Object.entries(kinds).map(([type, n]) => ({ type, label: label(type), n })),
      commands: ui?.commands ?? {}, stances: ui?.stances ?? [],
      powers: (ui?.supportPowers ?? []).map((p) => ({ key: p.key, name: p.name, ready: p.ready, active: p.active, charge: p.total ? 1 - p.remaining / p.total : 1 })),
      groups: ui?.groups ?? [],
      objectives: mission.filter((o) => o.status === 'active' && !o.secondary).map((o) => o.text).slice(0, 3),
      goals: mission.map((o) => ({ text: o.text, status: o.status, secondary: !!o.secondary, progress: o.progress ?? '' })),
      radar: !!ui?.radar, view, cc,
    };
  };

  const tick = () => {
    const snap = snapshot();
    if (snap) {
      const text = JSON.stringify(snap);
      if (text !== last) { last = text; post(snap); }
      if (snap.phase === 'playing') sendMinimap(window.store.getState().info);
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
        case 'pause': g.setPaused(!window.store.getState().paused); break;
        case 'quit': g.quit(); break;
      }
    },
  };
  tick();
  post({ type: 'ready' });
})();
