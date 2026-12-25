// The app's own controls over the battlefield: money and power at the top left, what a mode waits for at the top,
// group buttons at the left edge, and the command wheel's button at the right thumb. Everything else is the
// battlefield, which keeps the game's own touch controls (tap to select or order, drag for a box, pinch to zoom).
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../settings.dart';
import 'game_state.dart';
import 'cocommander.dart';
import 'minimap.dart';
import 'objectives.dart';
import 'wheel.dart';
import 'wheel_tree.dart';

class GameHud extends StatefulWidget {
  const GameHud({super.key, required this.state, required this.icons, required this.run, required this.minimap});

  final GameState state;
  final IconCache icons;
  final Run run;
  final MinimapPicture minimap;

  @override
  State<GameHud> createState() => _GameHudState();
}

class _GameHudState extends State<GameHud> {
  bool _open = false;
  ValueNotifier<PointerEvent?>? _slide;

  void _close() => setState(() {
        _open = false;
        _slide = null;
      });

  String? _modeText(String mode) => switch (mode) {
        '' => null,
        'place' => 'Drag, lift to build',
        'sell' => 'Tap a building to sell it',
        'repair' => 'Tap a building to repair it',
        'attackmove' => 'Tap where to attack-move',
        'guard' => 'Tap what to guard',
        _ => 'Tap the target',
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    if (!s.playing) return const SizedBox.shrink();
    final modeText = _modeText(s.mode);
    final ready = s.readyToPlace;
    return Stack(children: [
      // Money and power.
      Positioned(
        top: 8,
        left: 8,
        child: SafeArea(
          child: _Pill(child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('\$${s.cash}', style: const TextStyle(color: Color(0xFFF2E3B3), fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(width: 12),
            _PowerBar(provided: s.powerProvided, drained: s.powerDrained),
          ])),
        ),
      ),
      // What the current mode waits for, or a finished building to place.
      // Kept clear of money and power on the left and the pause button and radar on the right.
      if (modeText != null || ready != null)
        Positioned(
          top: 8,
          left: 170,
          right: 210,
          child: SafeArea(
            child: Center(
              child: _Pill(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(modeText ?? 'Building ready', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 10),
                  if (modeText != null)
                    _SmallButton('Cancel', () => widget.run({'do': 'cancelMode'}))
                  else
                    _SmallButton('Place', () => widget.run({'do': 'produce', 'queue': ready!.queue, 'item': ready.item}), accent: true),
                ]),
              ),
            ),
          ),
        ),
      // Selection.
      if (s.selected > 0 && modeText == null && ready == null)
        Positioned(
          top: 8,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Center(
              child: _Pill(
                child: Text(
                  s.selection.map((x) => '${x.n} ${x.label}').take(3).join(' · '),
                  style: const TextStyle(color: Color(0xFFDFF3C8), fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      // Squads at the left edge: only the ones the player saved, each with how many units it holds, and "+ Squad" while
      // units are selected and a slot is free. Tap a squad to select it (twice to jump to it); hold it to put the
      // current selection in its place. Nothing shows until there is something to save.
      Positioned(
        left: 8,
        top: 0,
        bottom: 0,
        child: SafeArea(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 4; i++)
                if (i < s.groups.length && s.groups[i] > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: SquadButton(
                      number: i + 1,
                      count: s.groups[i],
                      onTap: () => widget.run({'do': 'group', 'index': i, 'action': 'select'}),
                      onHold: s.selected > 0
                          ? () {
                              HapticFeedback.mediumImpact();
                              widget.run({'do': 'group', 'index': i, 'action': 'create'});
                            }
                          : null,
                    ),
                  ),
              if (s.selected > 0 && freeSquad(s.groups) != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: NewSquadButton(onTap: () {
                    HapticFeedback.mediumImpact();
                    widget.run({'do': 'group', 'index': freeSquad(s.groups), 'action': 'create'});
                  }),
                ),
            ]),
          ),
        ),
      ),
      // The top right: the minimap in the corner, and beside it the pause button with the mission's objectives under it.
      Positioned(
        top: 6,
        right: 8,
        child: SafeArea(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
              Semantics(
                button: true,
                label: 'Pause',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.run({'do': 'pause'});
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: const Icon(Icons.pause_rounded, color: Color(0xFFFFFFFF), size: 26),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              // The game's own feedback, from every screen (a screenshot of the battlefield goes with it).
              Semantics(
                button: true,
                label: 'Feedback',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.run({'do': 'feedback'});
                  },
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFFFFFFFF), size: 22),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ObjectivesChip(goals: s.goals),
            ]),
            const SizedBox(width: 8),
            Minimap(state: s, picture: widget.minimap, run: widget.run),
          ]),
        ),
      ),
      // The co-commander, along the bottom between the groups and the wheel's button.
      if (s.cc != null && !_open)
        Positioned(
          left: 70,
          bottom: 12,
          child: SafeArea(
            child: CoCommanderStrip(cc: s.cc!, paused: s.paused, run: widget.run, width: math.min(420, MediaQuery.sizeOf(context).width - 200)),
          ),
        ),
      // The wheel.
      if (_open)
        Positioned.fill(
          child: CommandWheel(root: buildWheel(s, widget.run), icons: widget.icons, onClose: _close, slide: _slide),
        ),
      // Its button.
      if (!_open)
        Positioned(
          right: 18,
          bottom: 18,
          child: SafeArea(
            child: Listener(
              onPointerDown: (e) {
                HapticFeedback.selectionClick();
                setState(() {
                  _slide = ValueNotifier<PointerEvent?>(e);
                  _open = true;
                });
              },
              onPointerMove: (e) => _slide?.value = e,
              onPointerUp: (e) => _slide?.value = e,
              onPointerCancel: (e) => _slide?.value = e,
              child: _WheelButton(progress: s.busyProgress, ready: ready != null || s.powers.any((p) => p.ready)),
            ),
          ),
        ),
      if (s.paused) Positioned.fill(child: PauseScreen(run: widget.run, prefs: s.prefs)),
    ]);
  }
}

/// Over the battlefield while the match is paused: go on, change settings, send feedback, or quit after a question,
/// so no single tap ends a match. (The website's Settings live in its HUD, which the app hides: they are here instead.)
class PauseScreen extends StatefulWidget {
  const PauseScreen({super.key, required this.run, this.prefs});
  final Run run;
  final Settings? prefs;

  @override
  State<PauseScreen> createState() => _PauseScreenState();
}

enum _PauseView { menu, quit, settings }

class _PauseScreenState extends State<PauseScreen> {
  _PauseView _view = _PauseView.menu;

  void _show(_PauseView v) => setState(() => _view = v);

  @override
  Widget build(BuildContext context) {
    if (_view == _PauseView.settings) return SettingsPanel(prefs: widget.prefs, run: widget.run, onClose: () => _show(_PauseView.menu));
        final asking = _view == _PauseView.quit;
    return ColoredBox(
      color: const Color(0xCC0B1116),
      child: SafeArea(
        child: Center(
          child: SizedBox(
            width: 300,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(asking ? 'Quit this match?' : 'Paused',
                  textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFEDEBE4), fontSize: 28, fontWeight: FontWeight.w800)),
              if (asking)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('The battle ends here and you go back to the menu.',
                      textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF9AA4A8), fontSize: 14)),
                ),
              const SizedBox(height: 18),
              if (asking) ...[
                _PauseButton('Keep playing', const Color(0xFF2F7D4F), () => _show(_PauseView.menu)),
                const SizedBox(height: 12),
                _PauseButton('Quit match', const Color(0xFF8A2A1C), () => widget.run({'do': 'quit'})),
              ] else ...[
                _PauseButton('Resume', const Color(0xFF2F7D4F), () => widget.run({'do': 'pause'})),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: _PauseButton('Settings', const Color(0xFF26323A), () => _show(_PauseView.settings), icon: Icons.tune_rounded)),
                  const SizedBox(width: 12),
                  Expanded(child: _PauseButton('Feedback', const Color(0xFF26323A), () => widget.run({'do': 'feedback'}), icon: Icons.chat_bubble_outline_rounded)),
                ]),
                const SizedBox(height: 12),
                _PauseButton('Quit match', const Color(0xFF26323A), () => _show(_PauseView.quit)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _PauseButton extends StatelessWidget {
  const _PauseButton(this.label, this.color, this.onTap, {this.icon});
  final String label;
  final Color color;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, color: const Color(0xFFF2E3B3), size: 20), const SizedBox(width: 8)],
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 17, fontWeight: FontWeight.w700))),
          ]),
        ),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
        child: child,
      );
}

class _SmallButton extends StatelessWidget {
  const _SmallButton(this.label, this.onTap, {this.accent = false});
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36, minWidth: 64),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: accent ? const Color(0xFF2F7D4F) : const Color(0xFF8A2A1C), borderRadius: BorderRadius.circular(18)),
          child: Text(label, style: const TextStyle(color: Color(0xFFFFFFFF), fontWeight: FontWeight.w700, fontSize: 14)),
        ),
      );
}

class _PowerBar extends StatelessWidget {
  const _PowerBar({required this.provided, required this.drained});
  final int provided, drained;

  @override
  Widget build(BuildContext context) {
    final low = drained > provided;
    final f = provided == 0 ? 0.0 : math.min(1.0, drained / provided);
    return SizedBox(
      width: 70,
      height: 10,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Stack(children: [
          Container(color: const Color(0xFF333333)),
          FractionallySizedBox(widthFactor: low ? 1 : f, child: Container(color: low ? const Color(0xFFFF6B4F) : const Color(0xFF9FCF7F))),
        ]),
      ),
    );
  }
}

/// The first squad slot with nothing in it, or null when all four are used.
int? freeSquad(List<int> groups) {
  for (var i = 0; i < 4; i++) {
    if (i >= groups.length || groups[i] == 0) return i;
  }
  return null;
}

class SquadButton extends StatelessWidget {
  const SquadButton({super.key, required this.number, required this.count, required this.onTap, this.onHold});
  final int number, count;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        onLongPress: onHold,
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: const Color(0xA6000000),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x55E9E2CF)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('Squad $number', style: const TextStyle(color: Color(0xFFF2E3B3), fontSize: 10.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.groups_rounded, size: 15, color: Color(0xFFFFFFFF)),
              const SizedBox(width: 3),
              Text('$count', style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 15, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
      );
}

class NewSquadButton extends StatelessWidget {
  const NewSquadButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: const Color(0x66000000),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xAA9FCF7F), width: 1.5),
          ),
          child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add_rounded, size: 20, color: Color(0xFF9FCF7F)),
            Text('Squad', style: TextStyle(color: Color(0xFF9FCF7F), fontSize: 11, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _WheelButton extends StatelessWidget {
  const _WheelButton({required this.progress, required this.ready});
  final double progress;
  final bool ready;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 72,
        height: 72,
        // The wheel opens on Build, so the button says Build: its other areas (units, powers, orders) are one tap in.
        child: CustomPaint(
          painter: _ButtonPainter(progress, ready),
          child: const Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.construction_rounded, color: Color(0xFFFFFFFF), size: 26),
              Text('Build', style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 11, fontWeight: FontWeight.w700, height: 1.1)),
            ]),
          ),
        ),
      );
}

class _ButtonPainter extends CustomPainter {
  _ButtonPainter(this.progress, this.ready);
  final double progress;
  final bool ready;

  @override
  void paint(Canvas c, Size size) {
    final o = size.center(Offset.zero), r = size.width / 2 - 6;
    c.drawCircle(o, r + 5, Paint()..color = const Color(0x55000000));
    c.drawCircle(o, r, Paint()..color = const Color(0xFF23506A));
    c.drawCircle(o, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = ready ? const Color(0xFFFFD27A) : const Color(0xFFE9E2CF));
    if (progress > 0) {
      c.drawArc(Rect.fromCircle(center: o, radius: r + 3), -math.pi / 2, 2 * math.pi * progress, false,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = const Color(0xFFD9A441));
    }
  }

  @override
  bool shouldRepaint(covariant _ButtonPainter old) => old.progress != progress || old.ready != ready;
}
