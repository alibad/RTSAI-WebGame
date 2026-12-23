// What the command wheel offers, built fresh from the game's state on every update: six areas on the inner ring
// (Build, Units, Powers, Orders, Army, Game), each opening into its choices, which may open again (Units > Vehicles >
// a tank). Names of units and buildings come from the game (the catalog's labels), never from this file.
import 'package:material_ui/material_ui.dart';

import 'game_state.dart';

typedef Run = void Function(Map<String, Object?> command);

class WheelNode {
  WheelNode(this.label, {this.color = const Color(0xFF7FB3D1), this.sub, this.icon, this.progress, this.badge = 0,
      this.lock, this.children, this.action, this.onHold, this.keepOpen = false, this.highlight = false});

  final String label;
  final Color color;
  final String? sub;
  final String? icon; // IconCache key
  final double? progress; // 0..1 production or charge, drawn as a ring segment
  final int badge; // how many are queued
  final String? lock; // why it can't be used now
  final List<WheelNode> Function()? children;
  final VoidCallback? action;
  final VoidCallback? onHold; // long press: hold or cancel production
  final bool keepOpen; // queue several in a row without reopening
  final bool highlight; // ready: a finished building to place, a charged power

  bool get enabled => lock == null && (action != null || children != null);
}

const areaColors = {
  'build': Color(0xFFD9A441),
  'units': Color(0xFF7FB3D1),
  'powers': Color(0xFFFF6B4F),
  'orders': Color(0xFF9FCF7F),
  'army': Color(0xFFC9A0E8),
  'game': Color(0xFFD8D0BD),
};

/// Generic words for the engine's queue types (not game names): the label an area shows for each queue.
String queueLabel(String type) => switch (type.toLowerCase()) {
      'building' => 'Structures',
      'defense' || 'defence' => 'Defenses',
      'infantry' => 'Infantry',
      'vehicle' => 'Vehicles',
      'aircraft' => 'Aircraft',
      'ship' || 'naval' => 'Navy',
      _ => type,
    };

String _money(int n) => '\$$n';

List<WheelNode> buildWheel(GameState s, Run run) {
  WheelNode item(ProductionQueue q, CatalogItem c, Color color) {
    final queued = q.queued.where((i) => i.name == c.name).toList();
    final front = queued.isEmpty ? null : queued.first;
    final ready = front?.done == true && c.isBuilding;
    final locked = !c.buildable && queued.isEmpty
        ? (c.requires.isEmpty ? 'unavailable' : 'needs ${c.requires.take(2).join(', ')}')
        : (!q.enabled ? 'no ${queueLabel(q.type).toLowerCase()} yet' : null);
    return WheelNode(
      c.label,
      color: color,
      icon: c.name,
      sub: ready ? 'Place' : front?.paused == true ? 'On hold' : _money(c.cost),
      progress: front == null || ready ? null : front.progress,
      badge: queued.length,
      lock: locked,
      highlight: ready,
      keepOpen: !c.isBuilding,
      action: () => run({'do': 'produce', 'queue': q.type, 'item': c.name}),
      onHold: queued.isEmpty ? null : () => run({'do': 'hold', 'queue': q.type, 'item': c.name}),
    );
  }

  WheelNode queueNode(ProductionQueue q, Color color) => WheelNode(
        queueLabel(q.type),
        color: color,
        sub: q.queued.isEmpty ? null : '${q.queued.length} queued',
        progress: q.queued.isEmpty || q.queued.first.done ? null : q.queued.first.progress,
        highlight: q.queued.any((i) => i.done && q.buildsStructures),
        lock: q.items.isEmpty ? 'nothing to build' : null,
        children: () => [for (final c in q.items) item(q, c, color)],
      );

  final build = s.queues.where((q) => q.buildsStructures).toList();
  final units = s.queues.where((q) => !q.buildsStructures && q.items.isNotEmpty).toList();
  final bc = areaColors['build']!, uc = areaColors['units']!, pc = areaColors['powers']!;
  final oc = areaColors['orders']!, ac = areaColors['army']!, gc = areaColors['game']!;
  final c = s.commands;
  final ready = s.readyToPlace;

  return [
    WheelNode('Build', color: bc,
        highlight: ready != null,
        sub: ready != null ? 'ready' : null,
        lock: build.isEmpty ? 'no base' : null,
        children: build.length == 1 ? () => queueNode(build.first, bc).children!() : () => [for (final q in build) queueNode(q, bc)]),
    WheelNode('Units', color: uc,
        lock: units.isEmpty ? 'no factory' : null,
        children: units.length == 1 ? () => queueNode(units.first, uc).children!() : () => [for (final q in units) queueNode(q, uc)]),
    WheelNode('Powers', color: pc,
        highlight: s.powers.any((p) => p.ready),
        lock: s.powers.isEmpty ? 'none yet' : null,
        children: () => [
              for (final p in s.powers)
                WheelNode(p.name, color: pc, icon: '\$power:${p.key}', progress: p.ready ? null : p.charge,
                    sub: p.ready ? 'ready' : '${(p.charge * 100).round()}%', highlight: p.ready,
                    lock: p.ready ? null : 'charging', action: () => run({'do': 'power', 'key': p.key})),
            ]),
    WheelNode('Orders', color: oc,
        lock: s.selected == 0 ? 'select units' : null,
        sub: s.selected == 0 ? null : '${s.selected} selected',
        children: () => [
              if (c['attackmove'] == true) WheelNode('Attack move', color: oc, sub: 'then tap', action: () => run({'do': 'mode', 'mode': 'attackmove'})),
              if (c['guard'] == true) WheelNode('Guard', color: oc, sub: 'then tap', action: () => run({'do': 'mode', 'mode': 'guard'})),
              if (c['stop'] == true) WheelNode('Stop', color: oc, action: () => run({'do': 'command', 'cmd': 'stop'})),
              if (c['deploy'] == true) WheelNode('Deploy', color: oc, action: () => run({'do': 'command', 'cmd': 'deploy'})),
              if (c['scatter'] == true) WheelNode('Scatter', color: oc, action: () => run({'do': 'command', 'cmd': 'scatter'})),
              if (s.stances.isNotEmpty)
                WheelNode('Stance', color: oc, children: () => [
                      for (final st in s.stances) WheelNode(_stance(st), color: oc, action: () => run({'do': 'command', 'cmd': 'stance', 'stance': st})),
                    ]),
            ]),
    WheelNode('Army', color: ac, children: () => [
          WheelNode('Whole army', color: ac, action: () => run({'do': 'selectAll'})),
          WheelNode('On screen', color: ac, action: () => run({'do': 'selectOnScreen'})),
          for (var i = 0; i < 4; i++)
            WheelNode('Group ${i + 1}', color: ac,
                sub: (i < s.groups.length && s.groups[i] > 0) ? '${s.groups[i]} units' : 'empty',
                action: () => run({'do': 'group', 'index': i, 'action': 'select'}),
                onHold: () => run({'do': 'group', 'index': i, 'action': 'create'})),
        ]),
    WheelNode('Base', color: gc, children: () => [
          WheelNode('Repair', color: gc, sub: 'then tap', action: () => run({'do': 'mode', 'mode': 'repair'})),
          WheelNode('Sell', color: gc, sub: 'then tap', action: () => run({'do': 'mode', 'mode': 'sell'})),
          WheelNode(s.paused ? 'Resume' : 'Pause', color: gc, action: () => run({'do': 'pause'})),
          WheelNode('Quit match', color: const Color(0xFFFF6B4F), action: () => run({'do': 'quit'})),
        ]),
  ];
}

String _stance(String s) => switch (s) {
      'AttackAnything' => 'Aggressive',
      'Defend' => 'Defensive',
      'ReturnFire' => 'Return fire',
      'HoldFire' => 'Hold fire',
      _ => s,
    };
