import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rtsai_mobile/menu/menu_data.dart';
import 'package:rtsai_mobile/menu/menus.dart';

Map<String, Object?> menuSample({String prepared = 'map-a', bool artReady = true}) => {
      'type': 'menu', 'classic': false, 'firstBattle': true,
      'factions': [
        {'id': 'n1', 'name': 'Nation One', 'side': 'Side A', 'description': 'First'},
        {'id': 'n2', 'name': 'Nation Two', 'side': 'Side B', 'description': 'Second'},
      ],
      'maps': [{'id': 'map-a', 'title': 'Map A', 'players': 2}, {'id': 'map-b', 'title': 'Map B', 'players': 4}],
      'bots': [{'type': 'easy', 'name': 'Easy'}, {'type': 'normal', 'name': 'Normal'}],
      'campaign': {'title': 'Story', 'arcs': [
        {'title': 'Act one', 'act': 'Act I', 'chapters': [
          {'id': 'c1', 'title': 'Chapter 1', 'location': 'Place', 'intro': 'Go.', 'faction': 'n1', 'done': true, 'playable': true},
          {'id': 'c2', 'title': 'Chapter 2', 'location': 'Place 2', 'intro': 'Go on.', 'faction': 'n1', 'done': false, 'playable': true},
          {'id': 'c3', 'title': 'Chapter 3', 'playable': false},
        ]},
      ]},
      'prepared': prepared, 'artReady': artReady,
    };

void main() {
  test('menu data: next chapter is the first one not won', () {
    final d = MenuData(menuSample());
    expect(d.hasCampaign, isTrue);
    expect(d.nextChapter?.id, 'c2');
    expect(d.ready('map-a'), isTrue);
    expect(MenuData(menuSample(artReady: false)).ready('map-a'), isFalse);
  });

  Future<List<Map<String, Object?>>> pump(WidgetTester tester, MenuData d, {String phase = 'setup'}) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MenuLayer(phase: phase, data: d, previews: const {}, run: sent.add))));
    return sent;
  }

  testWidgets('home: first battle starts at once; skirmish prepares the map and starts it', (tester) async {
    final sent = await pump(tester, MenuData(menuSample()));
    await tester.tap(find.text('Your first battle'));
    expect(sent.single, {'do': 'firstBattle'});
    sent.clear();
    await tester.tap(find.text('Skirmish'));
    await tester.pump();
    expect(sent.map((c) => c['do']), ['preview', 'prepare']);
    expect(sent.last, {'do': 'prepare', 'map': 'map-a', 'factions': ['n1', 'n2']});
    await tester.tap(find.text('Start'));
    expect(sent.last, {'do': 'startSkirmish', 'map': 'map-a', 'faction': 'n1', 'opponents': [{'faction': 'n2', 'bot': 'easy'}]});
  });

  testWidgets('skirmish: the opponent is picked from a list with full names', (tester) async {
    final sent = await pump(tester, MenuData(menuSample()));
    await tester.tap(find.text('Skirmish'));
    await tester.pump();
    await tester.tap(find.text('OPPONENT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Normal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    expect((sent.last['opponents'] as List).single, {'faction': 'n2', 'bot': 'normal'});
  });

  testWidgets('skirmish: Start waits for the chosen map', (tester) async {
    final sent = await pump(tester, MenuData(menuSample(prepared: 'map-a')));
    await tester.tap(find.text('Skirmish'));
    await tester.pump();
    await tester.tap(find.text('Map B'));
    await tester.pump();
    expect(sent.last['map'], 'map-b');
    expect(find.text('Loading the map…'), findsOneWidget);
    await tester.tap(find.text('Loading the map…'));
    expect(sent.where((c) => c['do'] == 'startSkirmish'), isEmpty);
  });

  testWidgets('campaign opens on the next chapter and starts it', (tester) async {
    final sent = await pump(tester, MenuData(menuSample(prepared: 'c2')));
    await tester.tap(find.textContaining('Campaign'));
    await tester.pump();
    expect(sent.last, {'do': 'prepareMission', 'id': 'c2'});
    expect(find.text('Go on.'), findsOneWidget);
    await tester.tap(find.text('Hard'));
    await tester.pump();
    await tester.tap(find.text('Start mission'));
    expect(sent.last, {'do': 'startMission', 'id': 'c2', 'difficulty': 'hard'});
  });

  testWidgets('boot and loading show a wait screen', (tester) async {
    await pump(tester, MenuData(menuSample()), phase: 'boot');
    expect(find.text('Starting the game…'), findsOneWidget);
    await pump(tester, MenuData(menuSample()), phase: 'loading');
    expect(find.text('Deploying your forces…'), findsOneWidget);
  });
}
