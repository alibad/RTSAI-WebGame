// The co-commander at the bottom of the screen, between the group buttons and the wheel: its status light, the threat
// bars and its latest line. Tap the line for the next suggestion. An order it recommends shows as a card above with
// Apply and Cancel, the same checks as the web game's card (web/src/ui/CoCommander.tsx).
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game_state.dart';
import 'wheel_tree.dart' show Run;

const _threatColors = {
  'calm': Color(0xFF9FCF7F),
  'guarded': Color(0xFFE8C95A),
  'high': Color(0xFFFF8A3D),
  'critical': Color(0xFFFF5A44),
};
const _stateColors = {
  'ready': Color(0xFF9FCF7F),
  'thinking': Color(0xFFD9A441),
  'error': Color(0xFFFF5A44),
  'offline': Color(0xFF5B625A),
};

class CoCommanderStrip extends StatelessWidget {
  const CoCommanderStrip({super.key, required this.cc, required this.paused, required this.run, this.width = 380});

  final CoCommanderInfo cc;
  final bool paused;
  final Run run;
  final double width;

  @override
  Widget build(BuildContext context) {
    final pending = cc.pendingId;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (cc.uncertain)
          _Card(children: [
            const Expanded(child: Text('The last order\'s outcome is unknown. Check the battlefield first.', style: _text)),
            _Button('Checked', () => run({'do': 'ccChecked'})),
          ])
        else if (pending != null)
          _Card(children: [
            const Icon(Icons.arrow_forward, size: 16, color: Color(0xFFF2E3B3)),
            const SizedBox(width: 6),
            Expanded(child: Text(cc.pendingText, maxLines: 3, overflow: TextOverflow.ellipsis, style: _text)),
            const SizedBox(width: 8),
            if (cc.applying)
              const Text('Applying…', style: TextStyle(color: Color(0xFFD9A441), fontSize: 13))
            else ...[
              _Button('Apply', paused ? null : () {
                HapticFeedback.mediumImpact();
                run({'do': 'ccDecide', 'id': pending, 'accept': true});
              }, accent: true),
              const SizedBox(width: 6),
              _Button('', () => run({'do': 'ccDecide', 'id': pending, 'accept': false}), icon: Icons.close),
            ],
          ]),
        if (pending != null || cc.uncertain) const SizedBox(height: 6),
        GestureDetector(
          onTap: cc.canAsk ? () => run({'do': 'ccAsk'}) : null,
          behavior: HitTestBehavior.opaque,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.radio, size: 16, color: _stateColors[cc.state] ?? _stateColors['offline']),
              const SizedBox(width: 8),
              _ThreatBars(level: cc.threatLevel, score: cc.threatScore),
              const SizedBox(width: 10),
              Flexible(child: Text(cc.line, maxLines: 2, overflow: TextOverflow.ellipsis, style: _text)),
              if (cc.canAsk) ...[
                const SizedBox(width: 8),
                const Icon(Icons.auto_awesome, size: 15, color: Color(0xFFF2E3B3)),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

const _text = TextStyle(color: Color(0xFFFFFFFF), fontSize: 13, height: 1.25);

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(
          color: const Color(0xCC0B1410),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x66F2E3B3)),
        ),
        child: Row(children: children),
      );
}

class _Button extends StatelessWidget {
  const _Button(this.label, this.onTap, {this.accent = false, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .45 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36, minWidth: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: accent ? const Color(0xFF2F7D4F) : const Color(0xFF3A3F38), borderRadius: BorderRadius.circular(18)),
            child: icon != null
                ? Icon(icon, size: 18, color: const Color(0xFFFFFFFF), semanticLabel: 'Cancel')
                : Text(label, style: const TextStyle(color: Color(0xFFFFFFFF), fontWeight: FontWeight.w700, fontSize: 14)),
          ),
        ),
      );
}

class _ThreatBars extends StatelessWidget {
  const _ThreatBars({required this.level, required this.score});
  final String level;
  final double score;

  @override
  Widget build(BuildContext context) {
    final color = _threatColors[level] ?? _threatColors['calm']!;
    final lit = math.max(1, (score / 20).ceil());
    return Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 5; i++)
        Container(
          width: 3,
          height: 6 + i * 2.5,
          margin: const EdgeInsets.only(right: 2),
          color: i < lit ? color : const Color(0xFF20261F),
        ),
    ]);
  }
}
