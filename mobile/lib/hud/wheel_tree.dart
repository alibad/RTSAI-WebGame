// What the command wheel offers, built fresh from the game's state on every update. Each of the app's buttons opens its
// own wheel, straight on its choices (owner, 2 January 2027: one menu for everything took too many taps): Build holds
// structures, Train units, Powers the support powers, Orders what the selected units can do; tapping a building opens
// what that building makes, with its repair and sale. Names of units and buildings come from the game (the catalog's labels), never from this file.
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
  'game': Color(0xFFD8D0BD),
};

/// Generic words for the engine's queue types (not game names): the label an area shows for each queue.
String queueLabel(String type) => switch (type.toLowerCase()) {
      'building' => 'Structures',
      'defense' || 'defence' || 'support' => 'Defenses',
      'infantry' => 'Infantry',
      'vehicle' => 'Vehicles',
      'aircraft' => 'Aircraft',
      'ship' || 'naval' => 'Navy',
      _ => type,
    };

String _money(int n) => '\$$n';

WheelNode _item(ProductionQueue q, CatalogItem c, Color color, Run run) {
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

WheelNode _queue(ProductionQueue q, Color color, Run run) => WheelNode(
      queueLabel(q.type),
      color: color,
      sub: q.queued.isEmpty ? null : '${q.queued.length} queued',
      progress: q.queued.isEmpty || q.queued.first.done ? null : q.queued.first.progress,
      highlight: q.queued.any((i) => i.done && q.buildsStructures),
      lock: q.items.isEmpty ? 'nothing to build' : null,
      children: () => [for (final c in q.items) _item(q, c, color, run)],
    );

/// Build: structures, and nothing else.
List<WheelNode> buildTree(GameState s, Run run) => [for (final q in s.structureQueues) _queue(q, areaColors['build']!, run)];

/// Train: every unit the player's buildings can make, without going to find the building.
List<WheelNode> trainTree(GameState s, Run run) => [for (final q in s.unitQueues) _queue(q, areaColors['units']!, run)];

List<WheelNode> powersTree(GameState s, Run run) {
  final pc = areaColors['powers']!;
  return [
    WheelNode('Powers', color: pc, children: () => [
          for (final p in s.powers)
            WheelNode(p.name, color: pc, icon: '\$power:${p.key}', progress: p.ready ? null : p.charge,
                sub: p.ready ? 'ready' : '${(p.charge * 100).round()}%', highlight: p.ready,
                lock: p.ready ? null : 'charging', action: () => run({'do': 'power', 'key': p.key})),
        ]),
  ];
}

/// What the selected units can be told.
List<WheelNode> ordersTree(GameState s, Run run) {
  final oc = areaColors['orders']!;
  final c = s.commands;
  return [
    if (c['attackmove'] == true) WheelNode('Attack move', color: oc, sub: 'then tap', action: () => run({'do': 'mode', 'mode': 'attackmove'})),
    if (c['guard'] == true) WheelNode('Guard', color: oc, sub: 'then tap', action: () => run({'do': 'mode', 'mode': 'guard'})),
    if (c['stop'] == true) WheelNode('Stop', color: oc, action: () => run({'do': 'command', 'cmd': 'stop'})),
    if (c['deploy'] == true) WheelNode('Deploy', color: oc, action: () => run({'do': 'command', 'cmd': 'deploy'})),
    if (c['scatter'] == true) WheelNode('Scatter', color: oc, action: () => run({'do': 'command', 'cmd': 'scatter'})),
    if (s.stances.isNotEmpty)
      WheelNode('Stance', color: oc, children: () => [
            for (final st in s.stances) WheelNode(_stance(st), color: oc, action: () => run({'do': 'command', 'cmd': 'stance', 'stance': st})),
          ]),
  ];
}

/// Inside a building the player tapped: what it makes first, then what can be done with the building itself.
List<WheelNode> buildingTree(GameState s, Selected b, Run run) {
  final gc = areaColors['game']!;
  return [
    for (final q in s.queues)
      if (b.produces.contains(q.type) && q.items.isNotEmpty) _queue(q, areaColors[q.buildsStructures ? 'build' : 'units']!, run),
    WheelNode(b.repairing ? 'Stop repair' : 'Repair', color: gc,
        sub: '${b.health}%', lock: b.health >= 100 ? 'not damaged' : null, highlight: b.repairing, keepOpen: true,
        action: () => run({'do': 'repairSelected'})),
    if (b.rally) WheelNode('Gather point', color: gc, sub: 'then tap', action: () => run({'do': 'rally'})),
    if (b.canPrimary && b.n == 1)
      WheelNode('Primary', color: gc, sub: b.primary ? 'units exit here' : null, highlight: b.primary, keepOpen: true, action: () => run({'do': 'primary'})),
    if (s.commands['deploy'] == true) WheelNode('Pack up', color: gc, action: () => run({'do': 'command', 'cmd': 'deploy'})),
    // Selling can't be undone, so it asks.
    WheelNode('Sell', color: areaColors['powers']!, children: () => [
          WheelNode(b.n == 1 ? 'Yes, sell it' : 'Yes, sell ${b.n}', color: areaColors['powers']!, action: () => run({'do': 'sellSelected'})),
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
