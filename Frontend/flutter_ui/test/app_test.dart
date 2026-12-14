import 'package:csqtt_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(android, (call) async {
          switch (call.method) {
            case 'settings':
              return {
                'version': '3.0.0',
                'active': 0,
                'profiles': [
                  {'slot': 0, 'name': 'Мой профиль'},
                ],
                'showLogs': true,
                'auth': 'workspace',
                'transport': 'tcp_tls',
                'gooby': true,
              };
            case 'routing':
              return {'ipBlackList': '192.0.2.1,192.0.2.2'};
            default:
              return null;
          }
        });
    const codec = StandardMethodCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['csqtt/state', 'csqtt/logs']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'listen' && name == 'csqtt/logs') {
          await messenger.handlePlatformMessage(
            name,
            codec.encodeSuccessEnvelope({
              'stats': 'Активных: 3',
              'entries': [
                {'id': 5, 'message': '[СЕТЬ] Поток готов', 'count': 30},
              ],
            }),
            (_) {},
          );
        }
        return null;
      });
    }
  });

  testWidgets('keeps statistics above a grouped log row', (tester) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    expect(find.text('Мой профиль'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Логи'));
    await tester.pumpAndSettle();
    expect(find.text('Поток готов'), findsOneWidget);
    expect(find.text('X30'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Активных: 3')).dy,
      lessThan(tester.getTopLeft(find.text('Поток готов')).dy),
    );
  });

  testWidgets('shows VK Workspace and Gooby in settings', (tester) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('VK Workspace'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('VK Workspace'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Gooby'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Gooby'), findsOneWidget);
  });

  testWidgets('VK mode picker offers only the supported modes', (tester) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    final workMode = find.bySemanticsLabel('Режим работы: VK Workspace');
    await tester.scrollUntilVisible(
      workMode,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(workMode);
    await tester.pumpAndSettle();
    expect(find.text('Авто ВК'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Авто'), findsOneWidget);
    expect(find.text('Капча'), findsNothing);
    expect(find.text('Авто API'), findsNothing);
    expect(find.text('Ручной'), findsNothing);
  });
}
