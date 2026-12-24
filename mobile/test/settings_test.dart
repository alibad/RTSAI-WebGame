import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rtsai_mobile/hud/game_state.dart';
import 'package:rtsai_mobile/hud/hud.dart';
import 'package:rtsai_mobile/settings.dart';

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

  testWidgets('feedback: Send waits for words, then opens a filled-in mail', (tester) async {
    await phone(tester);
    Uri? mailed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FeedbackPanel(where: 'Home screen', onClose: () {}, send: (m) async { mailed = m; return true; })),
    ));
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(mailed, isNull);
    await tester.tap(find.text('Hard to use'));
    await tester.enterText(find.byType(TextField), 'Placing is fiddly');
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(mailed!.scheme, 'mailto');
    expect(mailed!.path, feedbackAddress);
    final q = Uri.decodeComponent(mailed!.query);
    expect(q, contains('subject=RTS AI phone app: Controls'));
    expect(q, contains('Placing is fiddly'));
    expect(q, contains('Where: Home screen'));
    expect(find.textContaining('Your mail app has the report'), findsOneWidget);
  });

  testWidgets('feedback: the words stay readable and Send in reach with the keyboard open', (tester) async {
    await phone(tester);
    // An iPhone's landscape keyboard covers a little over half the screen.
    tester.view.viewInsets = FakeViewPadding(bottom: tester.view.physicalSize.height * .56);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FeedbackPanel(where: 'Home screen', onClose: () {}, send: (m) async => true)),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(TextField)).height, greaterThan(60));
    expect(find.text('Send').hitTestable(), findsOneWidget);
  });
}
