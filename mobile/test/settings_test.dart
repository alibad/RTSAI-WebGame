import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rtsai_mobile/hud/game_state.dart';
import 'package:rtsai_mobile/hud/hud.dart';

void main() {
  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('pause menu: settings change the volume and the co-commander', (tester) async {
    await phone(tester);
    final sent = <Map<String, Object?>>[];
    final prefs = Settings({'master': .5, 'effects': 1, 'music': .2, 'voice': 1, 'assist': 'suggest'});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PauseScreen(run: sent.add, prefs: prefs))));
    await tester.tap(find.text('Settings'));
    await tester.pump();
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    await tester.tap(find.text('Acts'));
    await tester.pump();
    expect(sent.last, {'do': 'setAssist', 'value': 'auto'});
    await tester.drag(find.byType(Slider).first, const Offset(-400, 0));
    await tester.pump();
    expect(sent.last['do'], 'setPref');
    expect(sent.last['key'], 'master');
    expect(sent.last['value'], 0.0);
    expect(find.text('0%'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pump();
    expect(find.text('Paused'), findsOneWidget);
  });

  testWidgets('pause menu: Feedback opens the game\'s own feedback', (tester) async {
    await phone(tester);
    final sent = <Map<String, Object?>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PauseScreen(run: sent.add))));
    await tester.tap(find.text('Feedback'));
    await tester.pump();
    expect(sent.last, {'do': 'feedback'});
  });

  test('state: the page\'s feedback dialog is reported open', () {
    expect(GameState.fromJson({'phase': 'playing', 'feedback': true}).feedback, isTrue);
    expect(GameState.fromJson({'phase': 'playing'}).feedback, isFalse);
  });
}
