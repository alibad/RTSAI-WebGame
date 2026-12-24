import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rtsai_mobile/hud/game_state.dart';
import 'package:rtsai_mobile/hud/cocommander.dart';
import 'package:rtsai_mobile/hud/hud.dart';
import 'package:rtsai_mobile/hud/minimap.dart';
import 'package:rtsai_mobile/hud/objectives.dart';
import 'package:rtsai_mobile/hud/wheel.dart';
import 'package:rtsai_mobile/hud/wheel_tree.dart';

Map<String, Object?> sample({bool tankDone = false}) => {
      'type': 'state', 'phase': 'playing', 'cash': 4200, 'power': {'provided': 200, 'drained': 120}, 'mode': '',
      'catalog': [
        {'type': 'Building', 'items': [
          {'name': 'powr', 'label': 'Plant A', 'cost': 300, 'buildable': true, 'building': true},
          {'name': 'weap', 'label': 'Factory B', 'cost': 2000, 'buildable': false, 'building': true, 'requires': ['Refinery C']},
        ]},
        {'type': 'Infantry', 'items': [{'name': 'e1', 'label': 'Squad D', 'cost': 100, 'buildable': true, 'building': false}]},
        {'type': 'Vehicle', 'items': [{'name': 'tank', 'label': 'Tank E', 'cost': 900, 'buildable': true, 'building': false}]},
      ],
      'queues': [
        {'type': 'Building', 'enabled': true, 'items': [if (tankDone) {'name': 'powr', 'progress': 1, 'paused': false, 'done': true}]},
        {'type': 'Vehicle', 'enabled': true, 'items': [{'name': 'tank', 'progress': .4, 'paused': false, 'done': false}]},
      ],
      'selection': [{'type': 'tank', 'label': 'Tank E', 'n': 3}],
      'commands': {'stop': true, 'attackmove': true, 'guard': true},
      'stances': ['AttackAnything', 'HoldFire'],
      'powers': [{'key': 'strike', 'name': 'Strike F', 'ready': true, 'active': false, 'charge': 1}],
      'groups': [3, 0, 0, 0],
    };

void main() {
  test('state parses and the tree follows it', () {
    final s = GameState.fromJson(sample());
    expect(s.queues.length, 3);
    expect(s.selected, 3);
    expect(s.busyProgress, closeTo(.4, 1e-9));
    final sent = <Map<String, Object?>>[];
    final root = buildWheel(s, sent.add);
    expect(root.map((n) => n.label), ['Build', 'Units', 'Powers', 'Orders', 'Army', 'Base']);
    final build = root[0].children!();
    expect(build.map((n) => n.label), ['Plant A', 'Factory B']); // one structure queue: its items directly
    expect(build[1].lock, 'needs Refinery C');
    final units = root[1].children!();
    expect(units.map((n) => n.label), ['Infantry', 'Vehicles']); // two unit queues: an area each
    final tank = units[1].children!().single;
    expect(tank.badge, 1);
    expect(tank.progress, closeTo(.4, 1e-9));
    tank.action!();
    expect(sent.single, {'do': 'produce', 'queue': 'Vehicle', 'item': 'tank'});
    expect(root[3].children!().map((n) => n.label), ['Attack move', 'Guard', 'Stop', 'Stance']);
  });

  test('a finished building asks to be placed', () {
    final s = GameState.fromJson(sample(tankDone: true));
    expect(s.readyToPlace, (queue: 'Building', item: 'powr'));
    final plant = buildWheel(s, (_) {})[0].children!().first;
    expect(plant.sub, 'Place');
    expect(plant.highlight, isTrue);
  });

  testWidgets('tap the button, an area, then a choice', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameHud(state: GameState.fromJson(sample()), icons: IconCache(), run: sent.add, minimap: MinimapPicture()))));
    expect(find.byType(CommandWheel), findsNothing);
    await tester.tap(find.byType(Listener).last);
    await tester.pumpAndSettle();
    expect(find.byType(CommandWheel), findsOneWidget);

    final g = WheelGeometry(const Size(844, 390));
    // Units sits at 60 degrees on the inner ring; it has two queues, so it opens Infantry / Vehicles outside.
    await tester.tapAt(g.at((g.r0 + g.r1) / 2, 60));
    await tester.pump();
    final outer = g.outer(2, 60);
    // Vehicles (the second) opens further: it moves inwards and its tank appears outside.
    await tester.tapAt(g.at((g.r2 + g.r3) / 2, (outer[1].$1 + outer[1].$2) / 2));
    await tester.pump();
    // The inner ring is now Infantry / Vehicles (two sectors, Vehicles at 180), the tank fans out around 180.
    final tank = g.outer(1, 180).single;
    await tester.tapAt(g.at((g.r2 + g.r3) / 2, (tank.$1 + tank.$2) / 2));
    await tester.pump();
    expect(sent, [{'do': 'produce', 'queue': 'Vehicle', 'item': 'tank'}]);
    expect(find.byType(CommandWheel), findsOneWidget, reason: 'units keep the wheel open to queue more');

    // Back twice and close from the centre.
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(g.center);
      await tester.pump();
    }
    expect(find.byType(CommandWheel), findsNothing);
  });

  testWidgets('slide from the button through an area to a choice', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameHud(state: GameState.fromJson(sample()), icons: IconCache(), run: sent.add, minimap: MinimapPicture()))));
    final button = tester.getCenter(find.byType(Listener).last);
    final gesture = await tester.startGesture(button);
    await tester.pump();
    final g = WheelGeometry(const Size(844, 390));
    // Powers (120 degrees) has one choice, fanned around 120.
    await gesture.moveTo(g.at((g.r0 + g.r1) / 2, 120));
    await tester.pump();
    final p = g.outer(1, 120).single;
    await gesture.moveTo(g.at((g.r2 + g.r3) / 2, (p.$1 + p.$2) / 2));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent, [{'do': 'power', 'key': 'strike'}]);
    expect(find.byType(CommandWheel), findsNothing);
  });

  testWidgets('the pause button is always there; quitting asks first', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    Future<void> show(bool paused) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: GameHud(state: GameState.fromJson({...sample(), 'paused': paused}), icons: IconCache(), run: sent.add, minimap: MinimapPicture()))));
    await show(false);
    expect(find.byType(PauseScreen), findsNothing);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    expect(sent.single, {'do': 'pause'});
    await show(true);
    await tester.tap(find.text('Quit match'));
    await tester.pump();
    expect(sent.where((c) => c['do'] == 'quit'), isEmpty);
    await tester.tap(find.text('Keep playing'));
    await tester.pump();
    await tester.tap(find.text('Resume'));
    expect(sent.last, {'do': 'pause'});
    await tester.tap(find.text('Quit match'));
    await tester.pump();
    await tester.tap(find.text('Quit match'));
    expect(sent.last, {'do': 'quit'});
  });

  testWidgets('when the match is decided the app controls give way to the page', (tester) async {
    Future<void> show(GameState s) => tester.pumpWidget(MaterialApp(home: Scaffold(body: GameHud(state: s, icons: IconCache(), run: (_) {}, minimap: MinimapPicture()))));
    await show(GameState.fromJson(sample()));
    expect(find.byType(Minimap), findsOneWidget);
    final over = GameState.fromJson({...sample(), 'phase': 'page', 'win': 'Won'});
    expect(over.playing, isFalse);
    expect(over.decided, isTrue);
    await show(over);
    expect(find.byType(Minimap), findsNothing);
  });

  test('minimap frame, radar and objectives parse', () {
    final s = GameState.fromJson({...sample(), 'radar': true, 'view': [0.1, 0.2, 0.5, 0.6],
      'goals': [
        {'text': 'Hold the bridge', 'status': 'complete', 'secondary': false, 'progress': ''},
        {'text': 'Destroy the base', 'status': 'active', 'secondary': false, 'progress': '2/5'},
        {'text': 'Save the scientist', 'status': 'failed', 'secondary': true, 'progress': ''},
      ]});
    expect(s.radar, isTrue);
    expect(s.view, const Rect.fromLTRB(0.1, 0.2, 0.5, 0.6));
    expect(s.goals.map((g) => g.status), ['complete', 'active', 'failed']);
    expect(minimapSize(2, 136), const Size(136, 68));
    expect(minimapSize(0.5, 136), const Size(68, 136));
  });

  testWidgets('dragging the minimap moves the camera; holding it sends the selection', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    final state = GameState.fromJson({...sample(), 'radar': false});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: Minimap(state: state, picture: MinimapPicture(), run: sent.add)))));
    expect(find.text('Radar offline'), findsOneWidget);
    await tester.tap(find.text('Radar offline'));
    expect(sent, isEmpty, reason: 'no radar, no camera jumps');

    final online = GameState.fromJson({...sample(), 'radar': true});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: Minimap(state: online, picture: MinimapPicture(), run: sent.add)))));
    final box = tester.getRect(find.byType(Container).first);
    await tester.tapAt(box.topLeft + const Offset(3 + 33, 3 + 66));
    await tester.pump();
    expect(sent.first['do'], 'lookAt');
    expect((sent.first['x'] as double), closeTo(.25, .01));
    expect((sent.first['y'] as double), closeTo(.5, .01));
    sent.clear();
    await tester.longPressAt(box.center);
    await tester.pump();
    expect(sent.last['do'], 'orderAt');
  });

  testWidgets('objectives open into the list', (tester) async {
    final goals = GameState.fromJson({...sample(), 'goals': [
      {'text': 'Hold the bridge', 'status': 'complete', 'secondary': false},
      {'text': 'Destroy the base', 'status': 'active', 'secondary': false, 'progress': '2/5'},
    ]}).goals;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: ObjectivesChip(goals: goals, width: 400)))));
    expect(find.text('Objectives 1/2'), findsOneWidget);
    await tester.tap(find.text('Objectives 1/2'));
    await tester.pump();
    expect(find.text('Destroy the base (2/5)'), findsOneWidget);
  });

  testWidgets('co-commander: tap for a suggestion, apply or cancel its order', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    Future<void> show(Map<String, Object?> cc) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: CoCommanderStrip(cc: CoCommanderInfo(cc), paused: false, run: sent.add, width: 700)))));
    await show({'state': 'ready', 'line': 'Tip', 'threat': {'level': 'high', 'score': 70}, 'canAsk': true});
    await tester.tap(find.text('Tip'));
    expect(sent.single, {'do': 'ccAsk'});
    sent.clear();
    await show({'state': 'ready', 'line': 'Tip', 'pending': {'id': 7, 'text': 'Build a refinery'}, 'canAsk': true});
    expect(find.text('Build a refinery'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    await tester.tap(find.byIcon(Icons.close));
    expect(sent, [{'do': 'ccDecide', 'id': 7, 'accept': true}, {'do': 'ccDecide', 'id': 7, 'accept': false}]);
    // The HUD shows it only when the page says it is on.
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameHud(state: GameState.fromJson(sample()), icons: IconCache(), run: sent.add, minimap: MinimapPicture()))));
    expect(find.byType(CoCommanderStrip), findsNothing);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameHud(state: GameState.fromJson({...sample(), 'cc': {'line': 'Tip'}}), icons: IconCache(), run: sent.add, minimap: MinimapPicture()))));
    expect(find.byType(CoCommanderStrip), findsOneWidget);
  });
}
