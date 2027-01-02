// RTS AI phone test app (phase 0 of the mobile plan): the web game inside a Flutter shell, to find out whether
// memory and speed hold up on a real iPhone or iPad before any store work. Three sources for the game:
//   live      https://rtsai.net/play/ (sign in on the page with email and password)
//   bundled   a build copied into the app by tools/stage-game.mjs, served offline from a loopback server
//   custom    any URL, e.g. a PC on the same Wi-Fi running tools/static-serve.mjs
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'benchmark.dart';
import 'game_server.dart';
import 'game_view.dart';

/// Hands-off runs (`flutter run --dart-define=RTSAI_AUTOTEST=bundled|live|<url>`): the app starts the test by itself
/// and prints `RTSAI_RESULT <json>` to the console when it ends, for a test driven from a Mac's terminal.
/// Launching any build with RTSAI_SCENARIO set (`devicectl device process launch -e`) runs that test on the bundled
/// game too, so the app a player has is the one measured, and one install covers every run.
String autotest = const String.fromEnvironment('RTSAI_AUTOTEST');

/// The garbage collector's settings for the game (`--dart-define=RTSAI_GC=soft-heap-limit=200m`), passed to the page
/// as its `?gc=`. The page's own default is soft-heap-limit=200m: the heap may fill 200 MB between full collections,
/// and WebAssembly memory never shrinks. Unset, the bundled game uses [bundledGc] and other sources the page's default.
const gcParams = String.fromEnvironment('RTSAI_GC');

/// Measured in the iPhone simulator (docs/PERFORMANCE.md): a skirmish peaks at about 340 MB instead of 400 in most
/// runs, with the same tick times. 96m saved nothing more, and neither changes the big battles.
const bundledGc = 'soft-heap-limit=128m';

/// The bundled game's budget for sprite sheets on the GPU, in MB (`?art=`, docs/PERFORMANCE.md): art loads when it is
/// first drawn and goes when it is not used, instead of about 500 MB held from the first match on.
const bundledArt = '192';

(Uri, String) withGc(Uri url, String label, {bool bundled = false, String gc = gcParams}) {
  final value = gc.isEmpty && bundled ? bundledGc : gc;
  final extra = {if (value.isNotEmpty) 'gc': value, if (bundled) 'art': bundledArt};
  return extra.isEmpty ? (url, label) : (url.replace(queryParameters: {...url.queryParameters, ...extra}), value.isEmpty ? label : '$label, gc $value');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (autotest.isEmpty && ((await deviceInfo())['scenario'] as String? ?? '').isNotEmpty) autotest = 'bundled';
  if (Platform.isAndroid) _inPackage = await androidFiles('/index.html') != null;
  runApp(const RtsaiTestApp());
}

const _steel = Color(0xFF23506A);
const _red = Color(0xFFCF3A24);
const _sand = Color(0xFFEFE6D2);

class RtsaiTestApp extends StatelessWidget {
  const RtsaiTestApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RTS AI',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: _steel, scaffoldBackgroundColor: _sand, useMaterial3: true),
        // Players land in the game, on its own menus. A hands-off test, or a build without the game inside (a
        // development build), opens the test page instead.
        home: autotest.isEmpty && bundledGame() != null ? const GameLauncher() : const HomePage(),
      );
}

/// Starts the in-app server for the bundled game and opens it as the app's first screen.
class GameLauncher extends StatefulWidget {
  const GameLauncher({super.key});

  @override
  State<GameLauncher> createState() => _GameLauncherState();
}

class _GameLauncherState extends State<GameLauncher> {
  (Uri, String)? _target;

  @override
  void initState() {
    super.initState();
    () async {
      final origin = await bundledGame()!.start();
      final target = withGc(origin.replace(queryParameters: {'profile': 'public', 'runtime': 'aot', 'private': '0'}), 'bundled', bundled: true);
      if (mounted) setState(() => _target = target);
    }();
  }

  @override
  Widget build(BuildContext context) {
    final t = _target;
    if (t == null) return const ColoredBox(color: Color(0xFF0B1116));
    return GameView(
      url: t.$1,
      sourceLabel: t.$2,
      standalone: true,
      // The test page replaces the game rather than opening over it: two games at once would not fit in memory.
      onTests: !_testPage ? null : () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomePage())),
    );
  }
}

enum Source { live, bundled, custom }

/// Where Flutter puts bundled assets inside the iOS app: Runner.app/Frameworks/App.framework/flutter_assets. Read
/// from disk there, the game's files stream with byte ranges instead of being loaded whole into memory.
/// On Android they stay inside the installed package ([androidFiles]).
GameServer? bundledGame() {
  if (Platform.isAndroid) return _inPackage ? GameServer.from(androidFiles) : null;
  if (!Platform.isIOS) return null;
  final dir = Directory('${File(Platform.resolvedExecutable).parent.path}/Frameworks/App.framework/flutter_assets/game');
  return File('${dir.path}/index.html').existsSync() ? GameServer(dir) : null;
}

bool _inPackage = false;

/// The menu's way to the test page (sources, speed test): in test builds only
/// (`--dart-define=RTSAI_TESTS=true`), not for the store's players.
const _testPage = bool.fromEnvironment('RTSAI_TESTS');

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Source _source = Source.live;
  final _custom = TextEditingController(text: 'http://192.168.1.10:3491/');
  Map<String, dynamic> _device = {};
  BenchmarkRun? _lastRun;
  GameServer? _server;
  final GameServer? _bundle = bundledGame();

  @override
  void initState() {
    super.initState();
    if (_bundle != null) _source = Source.bundled;
    deviceInfo().then((d) => setState(() => _device = d));
    if (autotest.isNotEmpty) {
      if (autotest == 'live') {
        _source = Source.live;
      } else if (autotest == 'bundled') {
        _source = Source.bundled;
      } else {
        _source = Source.custom;
        _custom.text = autotest;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(benchmark: true));
    }
  }

  Future<(Uri, String)> _target() async {
    final (url, label) = await _source0();
    return withGc(url, label, bundled: _source == Source.bundled);
  }

  Future<(Uri, String)> _source0() async {
    switch (_source) {
      case Source.live:
        return (Uri.parse('https://rtsai.net/play/'), 'live rtsai.net/play');
      case Source.bundled:
        _server ??= _bundle!;
        final origin = await _server!.start();
        return (origin.replace(queryParameters: {'profile': 'public', 'runtime': 'aot', 'private': '0'}), 'bundled');
      case Source.custom:
        return (Uri.parse(_custom.text.trim()), 'custom ${_custom.text.trim()}');
    }
  }

  Future<void> _open({required bool benchmark}) async {
    final (url, label) = await _target();
    if (!mounted) return;
    final run = await Navigator.of(context).push<BenchmarkRun?>(MaterialPageRoute(
      builder: (_) => GameView(url: url, sourceLabel: label, benchmark: benchmark),
    ));
    if (run != null && benchmark) setState(() => _lastRun = run);
    deviceInfo().then((d) => setState(() => _device = d));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Text('RTS AI phone test', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('Plays the web game in this app and measures it. Results are saved in Files > On My iPhone > RTS AI.'),
          const SizedBox(height: 16),
          _DeviceCard(_device),
          const SizedBox(height: 16),
          Text('Game', style: t.titleMedium),
          SegmentedButton<Source>(
            segments: [
              const ButtonSegment(value: Source.live, label: Text('Live site')),
              ButtonSegment(value: Source.bundled, label: const Text('Bundled'), enabled: _bundle != null),
              const ButtonSegment(value: Source.custom, label: Text('URL')),
            ],
            selected: {_source},
            onSelectionChanged: (s) => setState(() => _source = s.first),
          ),
          const SizedBox(height: 6),
          Text(switch (_source) {
            Source.live => 'rtsai.net/play. Sign in with email and password on the page (Google sign-in does not work inside apps).',
            Source.bundled => 'Built into the app, works offline, no sign-in. This is how a store version would run.',
            Source.custom => 'Any address, such as a PC on this Wi-Fi running tools/static-serve.mjs.',
          }),
          if (_source == Source.custom)
            TextField(controller: _custom, keyboardType: TextInputType.url, autocorrect: false, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _steel, minimumSize: const Size.fromHeight(52)),
                onPressed: () => _open(benchmark: false),
                child: const Text('Play'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _red, minimumSize: const Size.fromHeight(52)),
                onPressed: () => _open(benchmark: true),
                child: Text('Run test (${benchmarkScenarios.length} × $benchmarkSeconds s)'),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('The test plays a skirmish, the original-countries battle and the 200-unit battle, one minute each. '
              'Keep the phone plugged in or note the battery, and leave it on the table.'),
          if (_lastRun != null) ...[const SizedBox(height: 20), _RunCard(_lastRun!)],
        ]),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard(this.d);
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Wrap(spacing: 18, runSpacing: 6, children: [
            _kv('Device', '${d['model'] ?? '?'}'),
            _kv('System', '${d['system'] ?? '?'}'),
            _kv('Memory', d['physicalMemoryMB'] == null ? '?' : '${((d['physicalMemoryMB'] as num) / 1024).toStringAsFixed(1)} GB'),
            _kv('Heat', '${d['thermalState'] ?? '?'}'),
            if (d['lowPowerMode'] == true) _kv('Low power', 'on'),
          ]),
        ),
      );
}

Widget _kv(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(k, style: const TextStyle(fontSize: 13, color: Color(0xFF5D5A4E))),
      Text(v, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    ]);

class _RunCard extends StatelessWidget {
  const _RunCard(this.run);
  final BenchmarkRun run;

  @override
  Widget build(BuildContext context) {
    final rows = run.summary();
    Color tone(String v) => switch (v) { 'good' => const Color(0xFF2F7D4F), 'borderline' => const Color(0xFFB97A07), _ => _red };
    String n(double? v, [String unit = '']) => v == null ? '-' : '${v.round()}$unit';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Last test · ${run.source}', style: Theme.of(context).textTheme.titleMedium),
          if (run.webContentKilled)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('iOS closed the game: it ran out of memory.', style: TextStyle(color: _red, fontWeight: FontWeight.w700)),
            ),
          if (run.failure != null && !run.webContentKilled) Text(run.failure!, style: const TextStyle(color: _red)),
          if (run.env.isNotEmpty)
            Text('Cross-origin isolated: ${run.env['crossOriginIsolated'] == true ? 'yes' : 'no (slower fallback)'} · boot ${run.env['bootMs']} ms'),
          const SizedBox(height: 8),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: tone(r.verdict), shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(r.error != null
                    ? r.error!.substring(0, r.error!.length.clamp(0, 40))
                    : '${n(r.medianFps)} fps (low ${n(r.lowFps)}) · tick ${r.medianTickMs?.toStringAsFixed(1) ?? '-'} ms · ${n(r.peakWasmMB, ' MB')}'),
              ]),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy results'),
            onPressed: () => Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(run.toJson()))),
          ),
        ]),
      ),
    );
  }
}
