// The phone app's link to the game page: hides the web HUD during a match (the app draws its own controls), sends
// the app what its command wheel needs (money, power, production, selection, powers) and carries its commands to the
// engine through the same calls the web HUD makes (game.command, game.setMode, game.group). The battlefield's own
// touch controls (web/src/touch.ts: tap, box, pinch, long-press) keep working underneath.
// Injected by lib/game_view.dart; reports through the RtsaiUi channel; the app calls window.__rtsaiUi.run({...}).
(() => {
  if (window.__rtsaiUi) return;
  const post = (m) => { try { RtsaiUi.postMessage(JSON.stringify(m)); } catch (e) { /* not in the app */ } };
  const sentIcons = new Set();
  let last = '';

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
    const playing = s.phase === 'playing';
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
    return {
      type: 'state', phase: s.phase, paused: s.paused, win: ui?.win ?? '',
      cash: (ui?.cash ?? 0) + (ui?.storage ?? 0), power: ui?.power ?? null, mode: ui?.mode ?? '',
      queues, catalog,
      selection: Object.entries(kinds).map(([type, n]) => ({ type, label: label(type), n })),
      commands: ui?.commands ?? {}, stances: ui?.stances ?? [],
      powers: (ui?.supportPowers ?? []).map((p) => ({ key: p.key, name: p.name, ready: p.ready, active: p.active, charge: p.total ? 1 - p.remaining / p.total : 1 })),
      groups: ui?.groups ?? [],
      objectives: (ui?.mission?.objectives ?? []).filter((o) => o.status === 'active' && !o.secondary).map((o) => o.text).slice(0, 3),
    };
  };

  const tick = () => {
    const snap = snapshot();
    if (snap) {
      const text = JSON.stringify(snap);
      if (text !== last) { last = text; post(snap); }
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
        case 'pause': g.setPaused(!window.store.getState().paused); break;
        case 'quit': g.quit(); break;
      }
    },
  };
  tick();
  post({ type: 'ready' });
})();
