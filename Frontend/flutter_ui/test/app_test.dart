import 'package:csqtt_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final nativeDestinations = <Object?>[];
  final savedRouting = <Object?>[];
  setUp(() {
    SharedPreferences.setMockInitialValues({'peer_consent_notice_v2': true});
    nativeDestinations.clear();
    savedRouting.clear();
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
            case 'native':
              nativeDestinations.add(call.arguments);
              return null;
            case 'turn':
              return {
                'selected': '',
                'limit': 'ALL',
                'subnets': [
                  {'id': 'test', 'title': 'Тестовая подсеть', 'count': 9},
                ],
              };
            case 'resource':
              return {'active': false};
            case 'apps':
              return [
                {
                  'package': 'ru.ozon.app.android',
                  'label': 'OZON',
                  'system': false,
                },
              ];
            case 'saveRouting':
              savedRouting.add(call.arguments);
              return null;
            case 'routing':
              return {'ipBlackList': '192.0.2.1,192.0.2.2'};
            default:
              return null;
          }
        });
    const codec = StandardMethodCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['csqtt/state', 'csqtt/logs', 'csqtt/import']) {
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

  testWidgets('expands profiles inline without opening a dialog', (
    tester,
  ) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    final inlineProfiles = find.byKey(const ValueKey('inlineProfiles'));
    expect(inlineProfiles, findsNothing);
    await tester.tap(find.text('Мой профиль'));
    await tester.pumpAndSettle();
    expect(inlineProfiles, findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Добавить профиль'), findsOneWidget);
    await tester.tap(find.text('Мой профиль').first);
    await tester.pumpAndSettle();
    expect(inlineProfiles, findsNothing);
    expect(nativeDestinations, isEmpty);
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

  testWidgets(
    'filters counts and clears the current tab before native refresh',
    (tester) async {
      await tester.pumpWidget(const CsqttApp());
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Логи'));
      await tester.pumpAndSettle();
      expect(find.text('Инфо 30'), findsOneWidget);
      await tester.tap(find.text('Инфо 30'));
      await tester.pumpAndSettle();
      expect(find.text('Поток готов'), findsNothing);
      await tester.tap(find.text('Инфо 30'));
      await tester.pumpAndSettle();
      expect(find.text('Поток готов'), findsOneWidget);
      await tester.tap(find.byTooltip('Очистить логи'));
      await tester.pumpAndSettle();
      expect(find.text('Поток готов'), findsNothing);
      expect(find.text('Инфо 0'), findsOneWidget);
      expect(find.text('Активных: 3'), findsOneWidget);

      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      await messenger.handlePlatformMessage(
        'csqtt/logs',
        codec.encodeSuccessEnvelope({
          'stats': 'Активных: 3',
          'entries': [
            {'id': 5, 'message': '[СЕТЬ] Поток готов', 'count': 30},
            {'id': 6, 'message': '[WARN] Новый лог', 'level': 'WARN'},
          ],
        }),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.text('Поток готов'), findsNothing);
      expect(find.text('Новый лог'), findsOneWidget);
      expect(find.text('Предупреждения 1'), findsOneWidget);
    },
  );

  testWidgets('swipes between connection and logs in both directions', (
    tester,
  ) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    expect(find.text('Мой профиль'), findsOneWidget);
    await tester.dragFrom(const Offset(600, 300), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Поток готов'), findsOneWidget);
    await tester.dragFrom(const Offset(200, 300), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Мой профиль'), findsOneWidget);
  });

  testWidgets('sends an app blacklist rule when the routing sheet closes', (
    tester,
  ) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Роутинг'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Маршрутизация приложений'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OZON'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    expect(savedRouting, [containsPair('blackList', 'ru.ozon.app.android')]);
    expect(savedRouting.single, containsPair('kind', 'app'));
    expect(savedRouting.single, containsPair('white', false));
  });

  testWidgets('rotates on connect and pulses at two-second intervals', (
    tester,
  ) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    const codec = StandardMethodCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Future<void> state(Map<String, bool> data) async {
      await messenger.handlePlatformMessage(
        'csqtt/state',
        codec.encodeSuccessEnvelope(data),
        (_) {},
      );
      await tester.pump();
    }

    await state({'starting': true});
    bool flowerChild(Widget? child) => child is SizedBox && child.width == 188;
    final rotation = find.byWidgetPredicate(
      (widget) => widget is RotationTransition && flowerChild(widget.child),
    );
    expect(rotation, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.widget<RotationTransition>(rotation).turns.value,
      closeTo(.25, .02),
    );

    await state({'running': true});
    final pulse = find.byWidgetPredicate(
      (widget) => widget is ScaleTransition && flowerChild(widget.child),
    );
    expect(pulse, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.widget<ScaleTransition>(pulse).scale.value,
      closeTo(1.08, .01),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<ScaleTransition>(pulse).scale.value, closeTo(1, .01));

    await state({});
    expect(rotation, findsNothing);
    expect(pulse, findsNothing);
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

  testWidgets('mode picker offers Dion and MAX immediately in Flutter', (
    tester,
  ) async {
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
    expect(find.text('Дион'), findsOneWidget);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Авто'), findsOneWidget);
    expect(find.text('Капча'), findsNothing);
    expect(find.text('Авто API'), findsNothing);
    expect(find.text('Ручной'), findsNothing);
  });
  testWidgets('opens TURN settings and community links inside Flutter', (
    tester,
  ) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();

    Future<void> open(String title) async {
      final label = find.text(title);
      await tester.scrollUntilVisible(
        label,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
    }

    await open('TURN подсети');
    expect(find.text('Тестовая подсеть'), findsOneWidget);
    expect(find.text('Проверить пинг'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await open('Доп. ссылки');
    expect(find.text('Бесплатные конфиги'), findsOneWidget);
    expect(find.text('WDTT & CSQTT community'), findsOneWidget);
    expect(nativeDestinations, isEmpty);
  });

  testWidgets('opens resource measurement and profile forms inside Flutter', (
    tester,
  ) async {
    await tester.pumpWidget(const CsqttApp());
    await tester.pumpAndSettle();
    expect(find.text('V 3.0.0'), findsOneWidget);

    await tester.tap(find.byTooltip('Замер ресурсов'));
    await tester.pumpAndSettle();
    expect(find.text('Начать замер'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Добавить профиль'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('По подписке'));
    await tester.pumpAndSettle();
    expect(find.text('Импорт подписки'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Добавить профиль'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вручную'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'IP или домен'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Порт'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(nativeDestinations, isEmpty);
  });
}
