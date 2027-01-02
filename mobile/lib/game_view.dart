// The game in a full-screen web view (WKWebView on iOS), either to play or to run the benchmark.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'benchmark.dart';
import 'hud/game_state.dart';
import 'hud/hud.dart';
import 'hud/minimap.dart';
import 'menu/menu_data.dart';
import 'menu/menus.dart';

class GameView extends StatefulWidget {
  const GameView({super.key, required this.url, required this.sourceLabel, this.benchmark = false, this.standalone = false, this.onTests});

  /// Play mode draws the app's own controls (lib/hud) and hides the web HUD; the benchmark leaves the page as it is.
  bool get mobileUi => !benchmark;

  final Uri url;
  final String sourceLabel;
  final bool benchmark;

  /// The game is the app's first screen (lib/main.dart): no close button, as there is nothing behind it to go back to.
  final bool standalone;

  /// The menus' link to the test page, in test builds.
  final VoidCallback? onTests;

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> with WidgetsBindingObserver {
  late final WebViewController _web;
  BenchmarkRun? _run;
  String _status = '';
  Map<String, dynamic>? _last;
  Timer? _devicePoll;
  bool _probeStarted = false;
  Map<String, dynamic>? _unfinished; // the battle being played, as sampled so far
  GameState _game = GameState.empty();
  final IconCache _icons = IconCache();
  final MinimapPicture _minimap = MinimapPicture();
  MenuData? _menu;
  final Map<String, Uint8List> _previews = {};
  String _notice = ''; // why the player is back on the menu, when they did not choose it
  final List<DateTime> _restarts = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    if (widget.benchmark) _run = BenchmarkRun(widget.sourceLabel);

    var params = const PlatformWebViewControllerCreationParams();
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      // Sound and the briefing films play inline and without a tap, as the game expects.
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    }
    _web = WebViewController.fromPlatformCreationParams(
      params,
      // The page asks for the microphone for a voice note in its feedback; the phone still asks the player itself.
      onPermissionRequest: (r) async =>
          r.types.every((t) => t == WebViewPermissionResourceType.microphone) && await allowMicrophone() ? r.grant() : r.deny(),
    )
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..addJavaScriptChannel('RtsaiProbe', onMessageReceived: (m) => _onProbe(m.message))
      ..addJavaScriptChannel('RtsaiUi', onMessageReceived: (m) => _onUi(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          _startProbe();
          _startBridge();
        },
        onWebResourceError: (e) {
          // iOS ends the web view's content process when it uses too much memory: the main failure this test looks for.
          if (e.errorType == WebResourceErrorType.webContentProcessTerminated) _onKilled();
        },
      ));
    final platform = _web.platform;
    if (platform is WebKitWebViewController) platform.setInspectable(true); // Safari > Develop on a Mac can attach
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
      platform.setOnShowFileSelector((p) => pickFiles(p.acceptTypes, many: p.mode == FileSelectorMode.openMultiple));
    }
    _web.loadRequest(widget.url);

    if (_run != null) {
      _devicePoll = Timer.periodic(const Duration(seconds: 5), (_) async {
        final d = await deviceInfo();
        _run!.deviceSamples.add({'at': DateTime.now().difference(_run!.startedAt).inSeconds, ...d});
      });
      deviceInfo().then((d) => _run!.device = d);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _devicePoll?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  /// A call or another app comes in front: the battle waits on the pause screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && widget.mobileUi && _game.playing && !_game.paused) _send({'do': 'pause', 'on': true});
  }

  Future<void> _startBridge() async {
    if (!widget.mobileUi) return;
    await _web.runJavaScript(await rootBundle.loadString('assets/bridge.js'));
  }

  void _onUi(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    switch (m['type']) {
      case 'state':
        setState(() {
          _game = GameState.fromJson(m);
          if (_game.playing) _notice = '';
        });
      case 'icon':
        _icons.add(m['key'] as String, m['data'] as String);
      case 'menu':
        setState(() => _menu = MenuData(m));
      case 'preview':
        setState(() => _previews[m['id'] as String] = base64Decode(m['data'] as String));
      case 'minimap':
        _minimap.add(m['data'] as String, (m['aspect'] as num?)?.toDouble() ?? 1);
    }
  }

  Future<void> _send(Map<String, Object?> command) async {
    // The report's picture is the whole screen, taken before the dialog covers it.
    final shot = command['do'] == 'feedback' ? await screenshot() : null;
    await _post(shot == null ? command : {...command, 'shot': base64Encode(shot)});
  }

  Future<void> _post(Map<String, Object?> command) => _web.runJavaScript('window.__rtsaiUi && window.__rtsaiUi.run(${jsonEncode(command)})');

  Future<void> _startProbe() async {
    if (_run == null || _run!.finished || _probeStarted) return;
    // The live site may first show its sign-in page; the probe waits for the game's setup screen on whichever page
    // has the game (window.game). A navigation reloads the page, so try again on every finished load.
    final onGamePage = await _web.runJavaScriptReturningResult('location.pathname.startsWith(${jsonEncode(widget.url.path)})');
    if (onGamePage.toString() != 'true' && onGamePage.toString() != '1') {
      setState(() => _status = 'Sign in on the page; the test starts once the game loads');
      return;
    }
    _probeStarted = true;
    final probe = await rootBundle.loadString('assets/probe.js');
    final scenarios = await loadScenarios();
    await _web.runJavaScript(probe);
    await _web.runJavaScript('window.__rtsaiProbe(${jsonEncode(scenarios)}, $benchmarkSeconds)');
  }

  void _onProbe(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    final run = _run;
    if (run == null) return;
    setState(() {
      switch (m['type']) {
        case 'status':
          _status = m['text'] as String;
          debugPrint('RTSAI_STATUS $_status');
        case 'env':
          run.env = Map<String, dynamic>.from(m['env'] as Map);
        case 'sample':
          _last = Map<String, dynamic>.from(m['sample'] as Map);
          if (_unfinished?['scenario'] != m['scenario']) _unfinished = {'scenario': m['scenario'], 'samples': <Map<String, dynamic>>[]};
          (_unfinished!['samples'] as List).add(_last!);
          _status = '${m['scenario']}: ${_last!['t']} / $benchmarkSeconds s';
        case 'scenario':
          run.scenarios.add(Map<String, dynamic>.from(m['result'] as Map));
          _unfinished = null;
        case 'done':
          run.finished = true;
          _finish();
        case 'failed':
          run.failure = m['error'] as String?;
          run.finished = true;
          _finish();
      }
    });
  }

  void _onKilled() {
    final run = _run;
    if (run == null) {
      // iOS closed the game's page: load it again, so the player gets the menu back instead of a black screen. After
      // several times in a minute it would only go round in circles: say so and let the player choose when.
      final now = DateTime.now();
      _restarts.removeWhere((t) => now.difference(t) > const Duration(minutes: 1));
      _restarts.add(now);
      final lost = _game.playing;
      setState(() {
        _game = GameState.empty();
        _menu = null;
        _notice = _restarts.length > 3
            ? 'The game keeps running out of memory. Tap here to start it again.'
            : lost ? 'Your phone ran short of memory and closed that battle.' : _notice;
      });
      if (_restarts.length <= 3) _web.loadRequest(widget.url);
      return;
    }
    if (run.finished) {
      setState(() => _status = 'iOS closed the game (out of memory?)');
      return;
    }
    run.webContentKilled = true;
    // The page dies with its own record of the battle: keep the samples it had sent.
    if (_unfinished != null) run.scenarios.add({..._unfinished!, 'webContentKilled': true});
    run.failure = 'iOS ended the web view process during ${_status.isEmpty ? 'loading' : _status}';
    run.finished = true;
    _finish();
  }

  Future<void> _finish() async {
    _devicePoll?.cancel();
    final run = _run!;
    run.device = run.device.isEmpty ? await deviceInfo() : run.device;
    final file = await run.save();
    debugPrint('RTSAI_RESULT_FILE ${file.path}');
    // One line for a terminal-driven run (main.dart autotest); debugPrint would split it.
    // ignore: avoid_print
    print('RTSAI_RESULT ${jsonEncode(run.toJson())}');
    if (mounted) Navigator.of(context).pop(run);
  }

  @override
  Widget build(BuildContext context) {
    final s = _last;
    final screen = _screen(context, s);
    if (!widget.standalone) return screen;
    return PopScope(canPop: !_game.playing && !_game.decided && !_game.feedback, onPopInvokedWithResult: (left, _) => left ? null : _back(), child: screen);
  }

  /// Android's Back button in the game: closes the feedback form, or pauses and resumes; it never drops a match.
  void _back() {
    if (_game.feedback) {
      _web.runJavaScript("window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))");
    } else if (_game.playing) {
      _send({'do': 'pause'});
    }
  }

  Widget _screen(BuildContext context, Map<String, dynamic>? s) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(children: [
        Positioned.fill(child: WebViewWidget(controller: _web)),
        // While the game's feedback dialog is open the app's controls step aside (kept, so a menu comes back as it was).
        if (widget.mobileUi) Positioned.fill(child: Offstage(offstage: _game.feedback, child: GameHud(state: _game, icons: _icons, run: _send, minimap: _minimap))),
        // The app's own menus cover the page's while it starts, between matches and while a match is built.
        if (widget.mobileUi && const {'boot', 'setup', 'loading'}.contains(_game.phase))
          Positioned.fill(
            child: Offstage(offstage: _game.feedback, child: MenuLayer(
              phase: _game.phase,
              data: _menu,
              previews: _previews,
              run: _send,
              backdrop: NetworkImage(widget.url.resolve('menu/backdrop.webp').toString()),
              onTests: widget.onTests,
              notice: _notice,
              prefs: _game.prefs,
              onNotice: () {
                final stopped = _restarts.length > 3;
                setState(() => _notice = '');
                if (stopped) {
                  _restarts.clear();
                  _web.loadRequest(widget.url);
                }
              },
            )),
          ),
        if (widget.mobileUi && !_game.feedback && _game.report.isNotEmpty)
          Positioned(left: 0, right: 0, bottom: 62, child: SafeArea(child: Center(child: ReportStatus(report: _game.report, run: _send)))),
        if (!(widget.standalone && widget.mobileUi)) Positioned(
          top: 6,
          // In a match and on its result screen the corner is free. On the page's own menus its Multiplayer button is
          // there, and in a replay its sidebar: sit just left of them.
          left: widget.mobileUi ? null : 0,
          right: !widget.mobileUi ? 0 : (_game.playing ? 60 : _game.decided ? 6 : 184),
          child: Center(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (_run != null)
                  Text(
                    [
                      _status,
                      if (s != null) '${(s['fps'] as num?)?.round() ?? '-'} fps',
                      if (s != null) '${s['wasmMB']} MB',
                    ].where((t) => t.isNotEmpty).join('  ·  '),
                    style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 13),
                  ),
                IconButton(
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, color: Color(0xFFFFFFFF), size: 18),
                  onPressed: () async {
                    final run = _run;
                    if (run != null && !run.finished && run.scenarios.isNotEmpty) {
                      run.failure = 'stopped by the tester';
                      await run.save();
                    }
                    if (context.mounted) Navigator.of(context).pop(run);
                  },
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
