import 'package:csqtt_flutter/servers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
      expect(find.text('Маршрут через P2P'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
    },
  );
}
