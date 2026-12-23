// A mission's objectives beside the minimap: a chip with how many are done, which opens into the list. Hidden in a
// skirmish, which has none.
import 'package:material_ui/material_ui.dart';

import 'game_state.dart';

class ObjectivesChip extends StatefulWidget {
  const ObjectivesChip({super.key, required this.goals, this.width = 220});

  final List<Objective> goals;
  final double width;

  @override
  State<ObjectivesChip> createState() => _ObjectivesChipState();
}

class _ObjectivesChipState extends State<ObjectivesChip> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final goals = widget.goals;
    if (goals.isEmpty) return const SizedBox.shrink();
    final main = goals.where((g) => !g.secondary).toList();
    final done = main.where((g) => g.status == 'complete').length;
    final failed = goals.any((g) => g.status == 'failed' && !g.secondary);
    return GestureDetector(
      onTap: () => setState(() => _open = !_open),
      behavior: HitTestBehavior.opaque,
      child: Container(
        constraints: BoxConstraints(maxWidth: widget.width, maxHeight: 190),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(14)),
        child: _open
            ? SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  for (final g in goals) _Line(g),
                ]),
              )
            : Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(failed ? Icons.error_outline : Icons.flag_outlined, size: 16, color: failed ? const Color(0xFFFF8A70) : const Color(0xFFF2E3B3)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('Objectives $done/${main.length}',
                      overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ]),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.g);
  final Objective g;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (g.status) {
      'complete' => (Icons.check_circle, const Color(0xFF9FCF7F)),
      'failed' => (Icons.cancel, const Color(0xFFFF8A70)),
      _ => (Icons.radio_button_unchecked, const Color(0xFFE9E2CF)),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 15, color: color)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            [if (g.secondary) 'Bonus:', g.text, if (g.progress.isNotEmpty && g.status == 'active') '(${g.progress})'].join(' '),
            style: TextStyle(
              color: g.status == 'active' ? const Color(0xFFFFFFFF) : const Color(0xAAFFFFFF),
              fontSize: 12.5,
              decoration: g.status == 'complete' ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
      ]),
    );
  }
}
