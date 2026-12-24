// Benchmark run inside the game page (the web game's own hooks: window.game, window.store), the same steps as
// tools/release-smoke.mjs: prepare a scenario's map, start it, look at the player's units, then sample once a second.
// The app injects it as `window.__rtsaiProbe(scenarios, seconds)`; it reports through the RtsaiProbe channel.
(() => {
  const post = (m) => { try { RtsaiProbe.postMessage(JSON.stringify(m)); } catch (e) { /* not in the app */ } };
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const until = async (test, ms, what) => {
    const t0 = performance.now();
    while (!test()) {
      if (performance.now() - t0 > ms) throw new Error(`timed out waiting for ${what}`);
      await sleep(100);
    }
  };
  const st = () => window.store.getState();
  try { if (navigator.audioSession) navigator.audioSession.type = 'playback'; } catch (e) { /* as in bridge.js */ }
  // Is there sound? The page's audio state, what is playing, and the loudest sample that left the mixer since last asked.
  let tap = null;
  const sound = () => {
    try {
      const a = window.game.audio, ctx = a.ctx;
      if (!ctx) return { state: 'none' };
      if (!tap || tap.ctx !== ctx) {
        const node = ctx.createAnalyser(); node.fftSize = 32768; a.master.connect(node);
        tap = { ctx, node, buf: new Float32Array(node.fftSize) };
      }
      tap.node.getFloatTimeDomainData(tap.buf);
      let peak = 0; for (const v of tap.buf) if (Math.abs(v) > peak) peak = Math.abs(v);
      return { state: ctx.state, session: navigator.audioSession?.type ?? 'none', time: Math.round(ctx.currentTime * 10) / 10, sounds: a.playing.size, music: a.streams.size, peak: Math.round(peak * 1000) / 1000 };
    } catch (e) { return { state: `error: ${e}`.slice(0, 80) }; }
  };
  // The sprite sheets and other textures the page keeps on the graphics chip (RGBA, 4 bytes a pixel): outside the
  // game's WebAssembly memory, and part of what iOS counts against the page.
  const gpu = () => {
    try {
      let bytes = 0, n = 0;
      for (const t of window.game.renderer.textures.values()) { bytes += t.width * t.height * 4; n++; }
      return { textures: n, textureGpuMB: Math.round(bytes / 1048576) };
    } catch (e) { return {}; }
  };
  window.__rtsaiProbe = async (scenarios, seconds) => {
    const results = [];
    try {
      post({ type: 'status', text: 'waiting for the game to boot' });
      await until(() => window.store && ['setup', 'error'].includes(st().phase), 600000, 'the setup screen (sign in first on the live site)');
      if (st().phase === 'error') throw new Error(`the game failed to boot: ${st().error}`);
      const env = {
        crossOriginIsolated: self.crossOriginIsolated === true, sharedArrayBuffer: typeof SharedArrayBuffer !== 'undefined',
        userAgent: navigator.userAgent, screen: [screen.width, screen.height, devicePixelRatio], hardwareConcurrency: navigator.hardwareConcurrency ?? null,
        bootMs: Math.round(performance.now()),
      };
      post({ type: 'env', env });
      // As in the app (bridge.js): the page's own menus are not drawn, since the app's cover them, and a plain result screen.
      const css = document.createElement('style');
      css.textContent = 'html[data-app-menu] #root > div > :not(canvas) { display: none !important; } .oc-rays { display: none !important; } .oc-backdrop { -webkit-backdrop-filter: none !important; backdrop-filter: none !important; }';
      document.head.append(css);
      window.store.subscribe((s) => document.documentElement.toggleAttribute('data-app-menu', s.phase !== 'playing'));
      window.__stats = null;
      window.game.client.on('stats', (m) => { try { window.__stats = { wasmMB: m.heapBytes / 1048576, ...JSON.parse(m.json) }; } catch (e) { /* older worker */ } });
      for (const scenario of scenarios) {
        const name = scenario.__name;
        const r = { scenario: name, map: scenario.map, samples: [] };
        results.push(r);
        try {
          post({ type: 'status', text: `${name}: loading ${scenario.map}` });
          const t0 = performance.now();
          window.game.prepare(scenario.map);
          await until(() => st().preparedMap === scenario.map || st().phase === 'error', 300000, `${scenario.map} to load`);
          window.game.start(JSON.stringify(scenario));
          await until(() => st().phase === 'error' || (st().phase === 'playing' && !!window.game.client.cur), 300000, `${name} to start`);
          if (st().phase === 'error') throw new Error(st().error);
          r.startMs = Math.round(performance.now() - t0);
          const own = st().ui?.coach?.actors ?? [];
          if (own.length) window.game.lookAt(own.reduce((s, a) => s + a.x, 0) / own.length, own.reduce((s, a) => s + a.y, 0) / own.length);
          const tick0 = window.game.client.cur?.header.tick ?? 0;
          for (let s = 1; s <= seconds; s++) {
            await sleep(1000);
            if (st().phase !== 'playing') throw new Error(`left the match: ${st().phase} ${st().error ?? ''}`);
            const p = st().perf ?? {};
            const sample = {
              t: s, fps: p.fps, frameMs: p.frameMs, simTickMs: p.simTickMs, tps: p.tps, lateTicks: p.lateTicks,
              wasmMB: Math.round(window.__stats?.wasmMB ?? 0), managedMB: Math.round(window.__stats?.managedMB ?? 0),
              // What the WASM memory holds: the GC heap, the sprite sheets kept on the engine's side, and the gaps.
              heapMB: Math.round(window.__stats?.heapSizeMB ?? 0), textureMB: Math.round(window.__stats?.textureMB ?? 0),
              fragmentedMB: Math.round(window.__stats?.fragmentedMB ?? 0),
              audio: sound(), ...gpu(),
              tick: window.game.client.cur?.header.tick ?? 0, actors: window.game.client.cur?.actors.length ?? 0,
            };
            r.samples.push(sample);
            post({ type: 'sample', scenario: name, sample });
          }
          r.ticks = (window.game.client.cur?.header.tick ?? 0) - tick0;
          r.textures = window.game.renderer.textures.size;
          post({ type: 'status', text: `${name}: leaving the match` });
          window.game.quit();
          await sleep(2000);
          r.texturesAfterQuit = window.game.renderer.textures.size;
          r.gpuAfterQuit = gpu();
        } catch (e) {
          r.error = String(e).slice(0, 400);
          try { window.game.quit(); } catch (q) { /* already out */ }
          await sleep(2000);
        }
        post({ type: 'scenario', result: r });
      }
      post({ type: 'done', results });
    } catch (e) {
      post({ type: 'failed', error: String(e).slice(0, 400), results });
    }
  };
  post({ type: 'ready' });
})();
