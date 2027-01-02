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
    expect(s.progressOf(s.unitQueues), closeTo(.4, 1e-9));
    expect(s.progressOf(s.structureQueues), 0);
    final sent = <Map<String, Object?>>[];
    final build = buildTree(s, sent.add).single; // Build: structures only
    expect(build.label, 'Structures');
    expect(build.children!().map((n) => n.label), ['Plant A', 'Factory B']);
    expect(build.children!()[1].lock, 'needs Refinery C');
    final units = trainTree(s, sent.add);
    expect(units.map((n) => n.label), ['Infantry', 'Vehicles']);
    final tank = units[1].children!().single;
    expect(tank.badge, 1);
    expect(tank.progress, closeTo(.4, 1e-9));
    tank.action!();
    expect(sent.single, {'do': 'produce', 'queue': 'Vehicle', 'item': 'tank'});
    expect(ordersTree(s, sent.add).map((n) => n.label), ['Attack move', 'Guard', 'Stop', 'Stance']);
  });

  test('a finished building asks to be placed', () {
    final s = GameState.fromJson(sample(tankDone: true));
    expect(s.readyToPlace, (queue: 'Building', item: 'powr'));
    final plant = buildTree(s, (_) {}).single.children!().first;
    expect(plant.sub, 'Place');
    expect(plant.highlight, isTrue);
  });

  Future<List<Map<String, Object?>>> hud(WidgetTester tester, Map<String, Object?> state, {List<Map<String, Object?>>? into}) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = into ?? <Map<String, Object?>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameHud(state: GameState.fromJson(state), icons: IconCache(), run: sent.add, minimap: MinimapPicture()))));
    await tester.pumpAndSettle();
    return sent;
  }

  final g = WheelGeometry(const Size(844, 390));
  Offset outer(int i, int n, double around) {
    final sector = g.outer(n, around)[i];
    return g.at((g.r2 + g.r3) / 2, (sector.$1 + sector.$2) / 2);
  }

  Offset inner(int i, int n) => g.at((g.r0 + g.r1) / 2, i * 360 / n);

  testWidgets('Build is two taps: the button, then the structure', (tester) async {
    final sent = await hud(tester, sample());
    await tester.tap(find.text('Build'));
    await tester.pumpAndSettle();
    await tester.tapAt(outer(0, 2, 0));
    await tester.pumpAndSettle();
    expect(sent, [{'do': 'produce', 'queue': 'Building', 'item': 'powr'}]);
    expect(find.byType(CommandWheel), findsNothing);
  });

  testWidgets('Train opens on the units and stays open to queue more', (tester) async {
    final sent = await hud(tester, sample());
    await tester.tap(find.text('Train'));
    await tester.pumpAndSettle();
    await tester.tapAt(outer(0, 1, 0)); // infantry shows from the start
    await tester.tapAt(inner(1, 2)); // Vehicles
    await tester.pump();
    await tester.tapAt(outer(0, 1, 180));
    await tester.pump();
    expect(sent.map((c) => c['item']), ['e1', 'tank']);
    await tester.tapAt(g.center); // Close, in one tap
    await tester.pump();
    expect(find.byType(CommandWheel), findsNothing);
  });

  testWidgets('slide from a button to a choice', (tester) async {
    final sent = await hud(tester, sample());
    final gesture = await tester.startGesture(tester.getCenter(find.text('Powers')));
    await tester.pump();
    await gesture.moveTo(outer(0, 1, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(sent, [{'do': 'power', 'key': 'strike'}]);
    expect(find.byType(CommandWheel), findsNothing);
  });

  Map<String, Object?> inside({int health = 60}) => {...sample(), 'commands': <String, bool>{}, 'stances': <String>[], 'selection': [
        {'type': 'barr', 'label': 'Barracks G', 'n': 1, 'ids': [7], 'building': true, 'health': health, 'produces': ['Infantry'], 'canPrimary': true, 'rally': true},
      ]};
  Map<String, Object?> nothing() => {...sample(), 'selection': <Object>[]};

  testWidgets('tapping a building opens it: train, repair, gather point, sell after a question', (tester) async {
    final sent = await hud(tester, nothing());
    expect(find.byType(CommandWheel), findsNothing);
    await hud(tester, inside(), into: sent);
    expect(find.byType(CommandWheel), findsOneWidget);
    final s = GameState.fromJson(inside());
    expect(buildingTree(s, s.building!, sent.add).map((n) => n.label), ['Infantry', 'Repair', 'Gather point', 'Primary', 'Sell']);
    await tester.tapAt(outer(0, 1, 0));
    await tester.tapAt(inner(1, 5));
    await tester.pump();
    expect(sent, [{'do': 'produce', 'queue': 'Infantry', 'item': 'e1'}, {'do': 'repairSelected'}]);
    sent.clear();
    await tester.tapAt(inner(4, 5));
    await tester.pump();
    expect(sent, isEmpty, reason: 'selling asks first');
    await tester.tapAt(outer(0, 1, 4 * 72));
    await tester.pump();
    expect(sent, [{'do': 'sellSelected'}, {'do': 'deselect'}]);
    // Going into the same building again opens it again.
    await hud(tester, nothing(), into: sent);
    await hud(tester, inside(), into: sent);
    expect(find.byType(CommandWheel), findsOneWidget);
    // The gather point needs the building to stay selected.
    sent.clear();
    await tester.tapAt(inner(2, 5));
    await tester.pump();
    expect(sent, [{'do': 'rally'}]);
    await hud(tester, {...inside(), 'rally': true}, into: sent);
    expect(find.text('Tap where new units gather'), findsOneWidget);
    expect(find.byType(CommandWheel), findsNothing);
  });

  testWidgets('a whole building has nothing to repair; one that is lost closes its menu', (tester) async {
    final s = GameState.fromJson(inside(health: 100));
    expect(buildingTree(s, s.building!, (_) {})[1].lock, 'not damaged');
    final sent = await hud(tester, inside());
    await hud(tester, nothing(), into: sent);
    expect(find.byType(CommandWheel), findsNothing);
  });

  testWidgets('a selection shows its orders and a way out, also while a building waits to be placed', (tester) async {
    final sent = await hud(tester, sample());
    await tester.tap(find.text('Deselect'));
    expect(sent, [{'do': 'deselect'}]);
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    await tester.tapAt(inner(2, 4)); // Stop
    await tester.pumpAndSettle();
    expect(sent.last, {'do': 'command', 'cmd': 'stop'});
    await hud(tester, sample(tankDone: true), into: sent);
    expect(find.text('Building ready'), findsOneWidget);
    expect(find.text('Deselect'), findsOneWidget);
    await hud(tester, nothing(), into: sent);
    expect(find.text('Deselect'), findsNothing);
    await tester.tap(find.text('All'));
    expect(sent.last, {'do': 'selectAll'});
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
