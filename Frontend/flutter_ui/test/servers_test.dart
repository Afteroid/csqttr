import 'package:csqtt_flutter/servers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('centers a two-line message when no servers are configured', (
    tester,
  ) async {
    const channel = MethodChannel('csqtt/android');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'panelServers') return {'servers': []};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ServersScreen(onAdd: () {}, onManage: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final text = find.text('Пусто…\nДобавьте свой сервер через плюсик.');
    expect(text, findsOneWidget);
    expect(tester.widget<Text>(text).textAlign, TextAlign.center);
    expect(tester.widget<Text>(text).style!.fontSize, greaterThanOrEqualTo(20));
    expect(tester.getCenter(text).dx, 400);
    expect(tester.getCenter(text).dy, inInclusiveRange(270, 360));
  });

  testWidgets(
    'a deployed server opens in-app and the Panel button opens HTTPS',
    (tester) async {
      const channel = MethodChannel('csqtt/android');
      final opened = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'panelServers':
            return {
              'servers': [
                {
                  'id': 'deploy-0',
                  'name': 'Тестовая панель',
                  'host': 'test.example',
                  'port': 46002,
                  'path': 'panel-id',
                  'user': 'admin',
                },
              ],
            };
          case 'openPanelBrowser':
            opened.add((call.arguments as Map)['url'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ServersScreen(onAdd: () {})),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тестовая панель'));
      await tester.pumpAndSettle();
      expect(find.text('Использовать P2P'), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      expect(find.text('Войти'), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.text('Панель'));
      await tester.pumpAndSettle();
      expect(opened, ['https://test.example:46002/panel-id']);
      await tester.tap(find.text('Использовать P2P'));
      await tester.pumpAndSettle();
      expect(
        find.text('Укажите HTTPS-адрес панели, входящей в P2P-сеть.'),
        findsOneWidget,
      );
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
    },
  );
}
