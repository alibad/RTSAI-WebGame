// The app's own screens before a match, made for a phone held sideways: big tap targets, one decision per area,
// the Start button always under the right thumb. They cover the game page, which keeps running behind them, so a
// match starts as soon as the player taps Start.
//
//   Home      Your first battle (when the page offers it), Skirmish, Campaign
//   Skirmish  your nation · the map (its picture) · the opponent and how hard · Start
//   Campaign  the chapters by act · the chosen one's briefing · difficulty · Start mission

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../hud/game_state.dart' show Settings;
import '../hud/wheel_tree.dart' show Run;
import '../settings.dart';
import 'menu_data.dart';

const _ink = Color(0xFF0B1116);
const _panel = Color(0xE6121B22);
const _edge = Color(0x33E9E2CF);
const _sand = Color(0xFFF2E3B3);
const _text = Color(0xFFEDEBE4);
const _muted = Color(0xFF9AA4A8);
const _go = Color(0xFF2F7D4F);
const _pick = Color(0xFF23506A);

enum MenuScreen { home, skirmish, campaign }

class MenuLayer extends StatefulWidget {
  const MenuLayer({
    super.key,
    required this.phase,
    required this.data,
    required this.previews,
    required this.run,
    this.backdrop,
    this.onTests,
    this.notice = '',
    this.onNotice,
    this.prefs,
  });

  /// The player's settings, for the Settings panel.
  final Settings? prefs;

  /// Something the player should know on the way back to the menu (iOS closed the battle); a tap puts it away.
  final String notice;
  final VoidCallback? onNotice;

  /// The page's phase: boot (the engine starting), setup (the menus) or loading (a match being built).
  final String phase;
  final MenuData? data;
  final Map<String, Uint8List> previews;
  final Run run;

  /// The page's menu picture (menu/backdrop.webp beside the game), behind every screen.
  final ImageProvider? backdrop;

  /// The developer's test page, from a small link on the home screen.
  final VoidCallback? onTests;

  @override
  State<MenuLayer> createState() => _MenuLayerState();
}

class _MenuLayerState extends State<MenuLayer> {
  MenuScreen _screen = MenuScreen.home;

  /// Settings, over the menus.
  String _panel = '';

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final Widget body;
    if (widget.phase == 'boot' || d == null) {
      body = const _Waiting('Starting the game…');
    } else if (widget.phase == 'loading') {
      body = const _Waiting('Deploying your forces…');
    } else {
      body = switch (_screen) {
        MenuScreen.home => _Home(data: d, run: widget.run, open: (s) => setState(() => _screen = s), onTests: widget.onTests, panel: (p) => setState(() => _panel = p)),
        MenuScreen.skirmish => SkirmishScreen(data: d, previews: widget.previews, run: widget.run, back: () => setState(() => _screen = MenuScreen.home)),
        MenuScreen.campaign => CampaignScreen(data: d, previews: widget.previews, run: widget.run, back: () => setState(() => _screen = MenuScreen.home)),
      };
    }
    // Android's Back button goes back one screen, and leaves the app only from the home screen.
    return PopScope(
      canPop: _screen == MenuScreen.home && _panel.isEmpty,
      onPopInvokedWithResult: (left, _) {
        if (!left) setState(() => _panel.isNotEmpty ? _panel = '' : _screen = MenuScreen.home);
      },
      child: ColoredBox(
      color: _ink,
      child: Stack(fit: StackFit.expand, children: [
        if (widget.backdrop != null)
          Opacity(opacity: .35, child: Image(image: widget.backdrop!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xEE0B1116), Color(0x990B1116)], begin: Alignment.centerLeft, end: Alignment.centerRight),
          ),
        ),
        SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8), child: body)),
        if (widget.notice.isNotEmpty)
          SafeArea(
            child: Align(
              // Clear of the cards on the right and the link at the bottom left.
              alignment: Alignment.bottomLeft,
              child: _Tap(
                onTap: widget.onNotice,
                child: Container(
                  margin: const EdgeInsets.fromLTRB(20, 12, 12, 58),
                  constraints: const BoxConstraints(maxWidth: 290, minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(color: const Color(0xF23A2A1C), borderRadius: BorderRadius.circular(14), border: Border.all(color: _sand)),
                  child: Text(widget.notice, style: const TextStyle(color: _text, fontSize: 14, height: 1.3)),
                ),
              ),
            ),
          ),
        if (_panel == 'settings') SettingsPanel(prefs: widget.prefs, run: widget.run, onClose: () => setState(() => _panel = '')),
      ]),
    ));
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const _Title(),
          const SizedBox(height: 24),
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: _sand)),
          const SizedBox(height: 14),
          Text(text, style: const TextStyle(color: _text, fontSize: 16)),
        ]),
      );
}

class _Title extends StatelessWidget {
  const _Title({this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: 'RTS ', style: TextStyle(color: _text, fontSize: size, fontWeight: FontWeight.w800, letterSpacing: 1)),
          TextSpan(text: 'AI', style: TextStyle(color: _sand, fontSize: size, fontWeight: FontWeight.w800, letterSpacing: 1)),
        ]),
      );
}

// ── Home ────────────────────────────────────────────────────────────────────────────────────────────────────────

class _Home extends StatelessWidget {
  const _Home({required this.data, required this.run, required this.open, required this.panel, this.onTests});
  final MenuData data;
  final Run run;
  final void Function(MenuScreen) open;
  final VoidCallback? onTests;

  /// Opens 'settings'.
  final void Function(String) panel;

  @override
  Widget build(BuildContext context) {
    final next = data.nextChapter;
    return Row(children: [
      Expanded(
        flex: 4,
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            const Text('MODERN REAL-TIME STRATEGY', style: TextStyle(color: _muted, fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const _Title(size: 52),
            const SizedBox(height: 8),
            const Text('Build a base, raise an army, and command it with your fingers.', style: TextStyle(color: _text, fontSize: 14, height: 1.3)),
            const Spacer(),
            Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              PanelButton(icon: Icons.tune_rounded, label: 'Settings', onTap: () => panel('settings')),
              PanelButton(icon: Icons.chat_bubble_outline_rounded, label: 'Feedback', onTap: () => run({'do': 'feedback'})),
              if (onTests != null)
                GestureDetector(
                  onTap: onTests,
                  child: const Padding(padding: EdgeInsets.all(8), child: Text('Speed test', style: TextStyle(color: _muted, fontSize: 12, decoration: TextDecoration.underline))),
                ),
            ]),
          ]),
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        flex: 5,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (data.firstBattle)
            _BigCard(
              icon: Icons.play_arrow_rounded,
              eyebrow: 'NEW HERE? START WITH THIS',
              title: 'Your first battle',
              text: 'About 10 minutes against an easy opponent. The adviser shows each step.',
              accent: true,
              onTap: () => run({'do': 'firstBattle'}),
            ),
          _BigCard(icon: Icons.my_location_rounded, title: 'Skirmish', text: 'Pick a nation and a map, then defeat the AI.', onTap: () => open(MenuScreen.skirmish)),
          if (data.hasCampaign)
            _BigCard(
              icon: Icons.menu_book_rounded,
              title: data.campaignTitle.isEmpty ? 'Campaign' : 'Campaign · ${data.campaignTitle}',
              text: next == null ? 'Follow the story mission by mission.' : (next.done ? 'Play any chapter again.' : 'Next: ${next.title}'),
              onTap: () => open(MenuScreen.campaign),
            ),
        ]),
      ),
    ]);
  }
}

class _BigCard extends StatelessWidget {
  const _BigCard({required this.icon, required this.title, required this.text, required this.onTap, this.eyebrow, this.accent = false});
  final IconData icon;
  final String title, text;
  final String? eyebrow;
  final bool accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: _Tap(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: accent ? const Color(0xE61E4A35) : _panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent ? const Color(0x889FCF7F) : _edge),
            ),
            child: Row(children: [
              Icon(icon, color: _sand, size: 30),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (eyebrow != null) Text(eyebrow!, style: const TextStyle(color: Color(0xFF9FCF7F), fontSize: 10.5, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _text, fontSize: 19, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 13)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: _sand, size: 28),
            ]),
          ),
        ),
      );
}

// ── Skirmish ────────────────────────────────────────────────────────────────────────────────────────────────────

class SkirmishScreen extends StatefulWidget {
  const SkirmishScreen({super.key, required this.data, required this.previews, required this.run, required this.back});
  final MenuData data;
  final Map<String, Uint8List> previews;
  final Run run;
  final VoidCallback back;

  @override
  State<SkirmishScreen> createState() => _SkirmishScreenState();
}

/// The last choices, kept while the app runs.
String? _lastNation, _lastMap, _lastEnemy, _lastBot;

class _SkirmishScreenState extends State<SkirmishScreen> {
  late String _nation, _map, _enemy, _bot;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    String pick(String? saved, List<String> ids, [int fallback = 0]) =>
        saved != null && ids.contains(saved) ? saved : (ids.isEmpty ? '' : ids[fallback.clamp(0, ids.length - 1)]);
    final nations = d.nations.map((n) => n.id).toList();
    _nation = pick(_lastNation, nations);
    _enemy = pick(_lastEnemy, nations, 1);
    _map = pick(_lastMap, d.maps.map((m) => m.id).toList());
    _bot = pick(_lastBot, d.opponents.map((o) => o.type).toList());
    _prepare();
  }

  void _prepare() {
    if (_map.isEmpty) return;
    _lastNation = _nation;
    _lastMap = _map;
    _lastEnemy = _enemy;
    _lastBot = _bot;
    widget.run({'do': 'preview', 'map': _map});
    widget.run({'do': 'prepare', 'map': _map, 'factions': [_nation, _enemy]});
  }

  void _set(VoidCallback f) {
    setState(f);
    _prepare();
  }

  Future<void> _chooseNation({required bool enemy}) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF121B22),
      isScrollControlled: true,
      builder: (context) => _NationSheet(nations: widget.data.nations, selected: enemy ? _enemy : _nation, title: enemy ? 'Opponent nation' : 'Your nation'),
    );
    if (picked != null) _set(() => enemy ? _enemy = picked : _nation = picked);
  }

  Future<void> _chooseOpponent() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF121B22),
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .85,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Opponent', style: TextStyle(color: _text, fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final o in widget.data.opponents)
                    _ListTile(title: o.name, sub: '', selected: o.type == _bot, onTap: () => Navigator.of(context).pop(o.type)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
    if (picked != null) setState(() => _bot = _lastBot = picked);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final ready = d.ready(_map);
    final map = d.maps.where((m) => m.id == _map).firstOrNull;
    return Column(children: [
      _TopBar(title: 'Skirmish', back: widget.back, run: widget.run),
      const SizedBox(height: 8),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // The map: its picture large, the list to scroll under the thumb.
          Expanded(
            flex: 6,
            child: _Panel(
              label: 'Battlefield',
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  flex: 5,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ColoredBox(
                      color: const Color(0xFF05080A),
                      child: widget.previews[_map] != null
                          ? Image.memory(widget.previews[_map]!, fit: BoxFit.contain, gaplessPlayback: true, filterQuality: FilterQuality.medium)
                          : const Center(child: Icon(Icons.map_outlined, color: _muted, size: 40)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: ListView(padding: EdgeInsets.zero, children: [
                    for (final m in d.maps)
                      _ListTile(
                        title: m.title,
                        sub: '${m.players} players',
                        selected: m.id == _map,
                        onTap: () => _set(() => _map = m.id),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          // The sides and Start.
          SizedBox(
            width: 230,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _ChoiceTile(label: 'You play', value: d.nationName(_nation), onTap: () => _chooseNation(enemy: false)),
              const SizedBox(height: 6),
              _ChoiceTile(label: 'Against', value: d.nationName(_enemy), onTap: () => _chooseNation(enemy: true)),
              const SizedBox(height: 6),
              _ChoiceTile(label: 'Opponent', value: d.opponents.where((o) => o.type == _bot).map((o) => o.name).firstOrNull ?? '', onTap: _chooseOpponent),
              const Spacer(),
              if (d.mapError.isNotEmpty && d.prepared == _map)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(d.mapError, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFFF8A70), fontSize: 12)),
                ),
              _StartButton(
                label: 'Start',
                waiting: ready ? null : (map == null ? 'Choose a map' : 'Loading the map…'),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  widget.run({'do': 'startSkirmish', 'map': _map, 'faction': _nation, 'opponents': [{'faction': _enemy, 'bot': _bot}]});
                },
              ),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class _NationSheet extends StatelessWidget {
  const _NationSheet({required this.nations, required this.selected, required this.title});
  final List<Nation> nations;
  final String selected, title;

  @override
  Widget build(BuildContext context) {
    final sides = <String, List<Nation>>{};
    for (final n in nations) {
      (sides[n.side.isEmpty ? 'Nations' : n.side] ??= []).add(n);
    }
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .85,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: _text, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(children: [
                for (final side in sides.entries) ...[
                  if (sides.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: Text(side.key.toUpperCase(), style: const TextStyle(color: _muted, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
                    ),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final n in side.value)
                      _Tap(
                        onTap: () => Navigator.of(context).pop(n.id),
                        child: Container(
                          width: 170,
                          constraints: const BoxConstraints(minHeight: 52),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: n.id == selected ? _pick : const Color(0xFF1A252D),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: n.id == selected ? _sand : _edge),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text(n.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _text, fontSize: 15, fontWeight: FontWeight.w600)),
                            if (n.description.isNotEmpty)
                              Text(n.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 11.5)),
                          ]),
                        ),
                      ),
                  ]),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── Campaign ────────────────────────────────────────────────────────────────────────────────────────────────────

class CampaignScreen extends StatefulWidget {
  const CampaignScreen({super.key, required this.data, required this.previews, required this.run, required this.back});
  final MenuData data;
  final Map<String, Uint8List> previews;
  final Run run;
  final VoidCallback back;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

String _lastDifficulty = 'normal';

class _CampaignScreenState extends State<CampaignScreen> {
  String? _chapter;

  @override
  void initState() {
    super.initState();
    _choose(widget.data.nextChapter?.id);
  }

  void _choose(String? id) {
    if (id == null) return;
    setState(() => _chapter = id);
    widget.run({'do': 'prepareMission', 'id': id});
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final chapters = d.acts.expand((a) => a.chapters).toList();
    final c = chapters.where((x) => x.id == _chapter).firstOrNull;
    return Column(children: [
      _TopBar(title: d.campaignTitle.isEmpty ? 'Campaign' : d.campaignTitle, back: widget.back, run: widget.run),
      const SizedBox(height: 8),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 250,
            child: _Panel(
              label: 'Chapters',
              child: ListView(padding: EdgeInsets.zero, children: [
                for (final a in d.acts) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                    child: Text([if (a.act.isNotEmpty) a.act, a.title].join(' · ').toUpperCase(),
                        style: const TextStyle(color: _muted, fontSize: 10.5, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
                  ),
                  for (final ch in a.chapters)
                    _ListTile(
                      title: ch.title,
                      sub: ch.playable ? (ch.done ? 'Won' : ch.location) : 'Coming soon',
                      selected: ch.id == _chapter,
                      leading: ch.done ? Icons.check_circle : (ch.playable ? Icons.radio_button_unchecked : Icons.lock_outline),
                      onTap: ch.playable ? () => _choose(ch.id) : null,
                    ),
                ],
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: c == null
                ? const _Panel(label: 'Briefing', child: Center(child: Text('Choose a chapter', style: TextStyle(color: _muted))))
                : _Panel(
                    label: c.location.isEmpty ? 'Briefing' : 'Briefing · ${c.location}',
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.title, style: const TextStyle(color: _text, fontSize: 20, fontWeight: FontWeight.w700)),
                          if (c.faction.isNotEmpty)
                            Text('You command ${d.nationName(c.faction)}', style: const TextStyle(color: _sand, fontSize: 13)),
                          const SizedBox(height: 6),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Text(c.intro, style: const TextStyle(color: _text, fontSize: 14, height: 1.4)),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 190,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (widget.previews[c.id] != null)
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: ColoredBox(color: const Color(0xFF05080A), child: Image.memory(widget.previews[c.id]!, fit: BoxFit.contain, gaplessPlayback: true)),
                              ),
                            )
                          else
                            const Spacer(),
                          const SizedBox(height: 6),
                          _Segmented(
                            options: const [('easy', 'Easy'), ('normal', 'Normal'), ('hard', 'Hard')],
                            selected: _lastDifficulty,
                            onPick: (v) => setState(() => _lastDifficulty = v),
                          ),
                          const SizedBox(height: 6),
                          _StartButton(
                            label: 'Start mission',
                            waiting: d.ready(c.id) ? null : 'Loading the map…',
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              widget.run({'do': 'startMission', 'id': c.id, 'difficulty': _lastDifficulty});
                            },
                          ),
                        ]),
                      ),
                    ]),
                  ),
          ),
        ]),
      ),
    ]);
  }
}

// ── Parts ───────────────────────────────────────────────────────────────────────────────────────────────────────

class _Tap extends StatefulWidget {
  const _Tap({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_Tap> createState() => _TapState();
}

/// A tap target that dips a little while pressed, so a finger sees it took the touch.
class _TapState extends State<_Tap> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
        onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _down ? .97 : 1,
          duration: const Duration(milliseconds: 80),
          child: Opacity(opacity: widget.onTap == null ? .5 : 1, child: widget.child),
        ),
      );
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.back, required this.run});
  final String title;
  final VoidCallback back;
  final Run run;

  @override
  Widget build(BuildContext context) => Row(children: [
        _Tap(
          onTap: back,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(22), border: Border.all(color: _edge)),
            child: const Row(children: [
              Icon(Icons.arrow_back_rounded, color: _text, size: 20),
              SizedBox(width: 6),
              Text('Back', style: TextStyle(color: _text, fontSize: 15, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _text, fontSize: 22, fontWeight: FontWeight.w800))),
        PanelButton(icon: Icons.chat_bubble_outline_rounded, label: 'Feedback', onTap: () => run({'do': 'feedback'})),
      ]);
}

class _Panel extends StatelessWidget {
  const _Panel({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Expanded(child: child),
        ]),
      );
}

class _ListTile extends StatelessWidget {
  const _ListTile({required this.title, required this.sub, required this.selected, this.onTap, this.leading});
  final String title, sub;
  final bool selected;
  final IconData? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: _Tap(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? _pick : const Color(0x22FFFFFF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? _sand : Colors.transparent),
            ),
            child: Row(children: [
              if (leading != null) ...[Icon(leading, size: 18, color: selected ? _sand : _muted), const SizedBox(width: 8)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _text, fontSize: 14.5, fontWeight: FontWeight.w600)),
                  if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _muted, fontSize: 12)),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.label, required this.value, required this.onTap});
  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Tap(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(label.toUpperCase(), style: const TextStyle(color: _muted, fontSize: 10.5, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w700)),
              ]),
            ),
            const Icon(Icons.unfold_more_rounded, color: _sand),
          ]),
        ),
      );
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.options, required this.selected, required this.onPick});
  final List<(String, String)> options;
  final String selected;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: Row(children: [
          for (final (value, label) in options)
            Expanded(
              child: _Tap(
                onTap: () => onPick(value),
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: value == selected ? _pick : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: value == selected ? _text : _muted, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ]),
      );
}

class _StartButton extends StatelessWidget {
  const _StartButton({required this.label, required this.onTap, this.waiting});
  final String label;
  final VoidCallback onTap;

  /// Why it can't start yet (the map still loading); null when it can.
  final String? waiting;

  @override
  Widget build(BuildContext context) => _Tap(
        onTap: waiting == null ? onTap : null,
        child: Container(
          height: 58,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: waiting == null ? _go : const Color(0xFF2A3A33), borderRadius: BorderRadius.circular(16)),
          child: waiting == null
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                  const SizedBox(width: 6),
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
                ])
              : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _sand)),
                  const SizedBox(width: 10),
                  Flexible(child: Text(waiting!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _text, fontSize: 14))),
                ]),
        ),
      );
}
