// The app's own controls over the battlefield: money and power at the top left, what a mode waits for at the top,
// group buttons at the left edge, and the command wheel's button at the right thumb. Everything else is the
// battlefield, which keeps the game's own touch controls (tap to select or order, drag for a box, pinch to zoom).
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
        'place' => 'Tap beside your base. Red: not there',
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
      if (modeText != null || ready != null)
        Positioned(
          top: 8,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Center(
              child: _Pill(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(modeText ?? 'Building ready', style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 14, fontWeight: FontWeight.w600)),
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
      // Groups: tap selects, hold saves the selection.
      Positioned(
        left: 8,
        top: 0,
        bottom: 0,
        child: SafeArea(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: _GroupButton(
                    index: i,
                    count: i < s.groups.length ? s.groups[i] : 0,
                    onTap: () => widget.run({'do': 'group', 'index': i, 'action': 'select'}),
                    onHold: () {
                      HapticFeedback.mediumImpact();
                      widget.run({'do': 'group', 'index': i, 'action': 'create'});
                    },
                  ),
                ),
            ]),
          ),
        ),
      ),
      // Pause, always in reach at the top right. Quitting is on the pause screen, behind a question.
      Positioned(
        top: 4,
        right: 8,
        child: SafeArea(
          child: Semantics(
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
        ),
      ),
      // Minimap under the pause button at the top right, and the objectives beside it: below it the open list would run
      // under the wheel's button.
      Positioned(
        top: 50,
        right: 8,
        child: SafeArea(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.only(top: 10, right: 6), child: ObjectivesChip(goals: s.goals)),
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
      if (s.paused) Positioned.fill(child: PauseScreen(run: widget.run)),
    ]);
  }
}

/// Over the battlefield while the match is paused: go on, or quit after a question, so no single tap ends a match.
class PauseScreen extends StatefulWidget {
  const PauseScreen({super.key, required this.run});
  final Run run;

  @override
  State<PauseScreen> createState() => _PauseScreenState();
}

class _PauseScreenState extends State<PauseScreen> {
  bool _asking = false;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xCC0B1116),
        child: SafeArea(
          child: Center(
            child: SizedBox(
              width: 300,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_asking ? 'Quit this match?' : 'Paused',
                    textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFEDEBE4), fontSize: 28, fontWeight: FontWeight.w800)),
                if (_asking)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('The battle ends here and you go back to the menu.',
                        textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF9AA4A8), fontSize: 14)),
                  ),
                const SizedBox(height: 18),
                if (_asking) ...[
                  _PauseButton('Keep playing', const Color(0xFF2F7D4F), () => setState(() => _asking = false)),
                  const SizedBox(height: 12),
                  _PauseButton('Quit match', const Color(0xFF8A2A1C), () => widget.run({'do': 'quit'})),
                ] else ...[
                  _PauseButton('Resume', const Color(0xFF2F7D4F), () => widget.run({'do': 'pause'})),
                  const SizedBox(height: 12),
                  _PauseButton('Quit match', const Color(0xFF26323A), () => setState(() => _asking = true)),
                ],
              ]),
            ),
          ),
        ),
      );
}

class _PauseButton extends StatelessWidget {
  const _PauseButton(this.label, this.color, this.onTap);
  final String label;
  final Color color;
  final VoidCallback onTap;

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
          child: Text(label, style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 17, fontWeight: FontWeight.w700)),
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

class _GroupButton extends StatelessWidget {
  const _GroupButton({required this.index, required this.count, required this.onTap, required this.onHold});
  final int index, count;
  final VoidCallback onTap, onHold;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        onLongPress: onHold,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: Color.fromRGBO(0, 0, 0, count > 0 ? .6 : .32), borderRadius: BorderRadius.circular(12)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('${index + 1}', style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 17, fontWeight: FontWeight.w700)),
            Text(count > 0 ? '$count' : 'hold', style: const TextStyle(color: Color(0xFFCFD8C0), fontSize: 11)),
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
        child: CustomPaint(painter: _ButtonPainter(progress, ready)),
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
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFFFFFFFF);
    c.drawCircle(o, r * .42, p);
    c.drawCircle(o, 3, Paint()..color = const Color(0xFFFFFFFF));
    for (var i = 0; i < 4; i++) {
      final a = i * math.pi / 2;
      c.drawLine(o + Offset(math.cos(a), math.sin(a)) * r * .42, o + Offset(math.cos(a), math.sin(a)) * r * .62, p);
    }
  }

  @override
  bool shouldRepaint(covariant _ButtonPainter old) => old.progress != progress || old.ready != ready;
}
