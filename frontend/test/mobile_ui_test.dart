import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/l10n/app_locale.dart';
import 'package:frontend/mobile/modals/mobile_add_profile_modals.dart';
import 'package:frontend/mobile/modals/mobile_profile_picker.dart';
import 'package:frontend/mobile/modals/v2_dialog_container.dart';
import 'package:frontend/mobile/screen/mobile_root.dart';
import 'package:frontend/mobile/widgets/v2_bottom_bar.dart';
import 'package:frontend/mobile/widgets/v2_buttons.dart';
import 'package:frontend/mobile/widgets/v2_flower_button.dart';
import 'package:frontend/mobile/widgets/v2_top_bar.dart';
import 'package:frontend/models/server_profile.dart';
import 'package:frontend/service/db.dart';
import 'package:frontend/service/logs.dart';

import 'support/test_db.dart';

void main() {
  late TestDatabase db;

  setUpAll(() async {
    db = await TestDatabase.open();
  });

  tearDownAll(() async {
    // Give Isar watchers a tick to detach before closing
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await db.close().timeout(const Duration(seconds: 3), onTimeout: () {});
  });

  setUp(() async {
    await db.clear();
    await DbService.getSettings();
  });

  testWidgets(
    'Mobile UI tabs, routing modals, and sheets work without errors',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });

      await tester.runAsync(() async {
        await DbService.updateSettings((st) => st..hashes = 'Ручной');
        await DbService.saveProfile(
          ServerProfile(
            name: 'Test Node',
            ip: '203.0.113.10',
            port: 46000,
            password: 'secret',
            power: 20,
          ),
        );
        final loaded = await DbService.getProfiles();
        expect(loaded.map((e) => e.name), contains('Test Node'));
      });

      await tester.pumpWidget(
        const MaterialApp(home: MobileRoot(checkUpdates: false)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      Future<void> verifySheetClosed(String reason) async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(tester.takeException(), isNull, reason: reason);
        final closeBtn = find.byIcon(Icons.close_rounded);
        expect(closeBtn, findsOneWidget, reason: '$reason: close missing');
        expect(
          tester.getRect(closeBtn).top,
          lessThan(914.3),
          reason: '$reason: offscreen',
        );
        await tester.tap(closeBtn);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      expect(find.byType(V2FlowerButton), findsOneWidget);
      expect(find.byType(V2BottomBar), findsOneWidget);
      expect(find.text('Test Node'), findsOneWidget);

      // 1. Version sheet
      await tester.tap(find.byType(V2VersionPill).first);
      await verifySheetClosed('Version sheet');

      // 2. Add menu -> manual profile modal & subscription import modal
      await tester.tap(find.byType(V2CircleIconButton).first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(V2AddProfileMenuOverlay), findsOneWidget);
      await tester.tap(find.text(S.addManually));
      await verifySheetClosed('Add manual profile');

      await tester.tap(find.byType(V2CircleIconButton).first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text(S.addFromSubscription));
      await verifySheetClosed('Subscription import');

      // 3. Profile picker -> edit profile -> close picker
      await tester.tap(find.text('Test Node'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(MobileProfilePickerMenu), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_rounded).first);
      await verifySheetClosed('Edit profile from picker');

      // Close the profile picker overlay before switching bottom tabs
      await tester.tap(find.text('Test Node'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      // 4. Logs tab -> search filter -> clear confirm
      LogService.developerMode = true;
      LogService().add('[CONNECT] alpha line');
      LogService().add('[CONNECT] beta line');
      await tester.tap(find.bySemanticsLabel(S.mobTabLogs));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text(S.mobTabLogs), findsOneWidget);
      expect(find.text('alpha line'), findsOneWidget);
      expect(find.text('beta line'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('v2_logs_search_field')),
        'alpha',
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('alpha line'), findsOneWidget);
      expect(find.text('beta line'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('beta line'), findsOneWidget);
      LogService.developerMode = false;
      await tester.tap(find.byIcon(Icons.delete_rounded));
      await verifySheetClosed('Logs clear confirm');

      // 5. Deploy tab -> Add server sheet
      await tester.tap(find.bySemanticsLabel(S.mobTabDeploy));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text(S.mobDeployTopTitle), findsOneWidget);
      expect(find.text(S.mobDeployNoServersTitle), findsOneWidget);
      await tester.tap(find.text(S.mobDeployAddServer));
      await verifySheetClosed('Deploy add server sheet');

      // 6. Routing tab + all routing modals
      await tester.tap(find.bySemanticsLabel(S.mobTabRouting));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text(S.mobRoutingAppsTitle), findsOneWidget);
      expect(find.text(S.mobRoutingIpsTitle), findsOneWidget);
      expect(find.text(S.mobRoutingDomainsTitle), findsOneWidget);
      expect(find.text(S.mobRoutingImportExportTitle), findsOneWidget);

      for (final title in [
        S.mobRoutingAppsTitle,
        S.mobRoutingIpsTitle,
        S.mobRoutingDomainsTitle,
        S.mobRoutingImportExportTitle,
      ]) {
        await tester.tap(find.text(title));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull, reason: 'Exception on $title');
        final containerFinder = find.byType(V2DialogContainer);
        expect(
          containerFinder,
          findsOneWidget,
          reason: 'Container missing for $title',
        );
        final rect = tester.getRect(containerFinder);
        final closeBtn = find.byIcon(Icons.close_rounded);
        final closeRect = tester.getRect(closeBtn);
        expect(
          rect.height,
          greaterThan(100),
          reason: 'Height too small for $title: $rect',
        );
        expect(
          closeRect.top,
          lessThan(914.3),
          reason: 'Offscreen for $title: $closeRect',
        );
        await tester.tap(closeBtn);
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // 7. Settings overlay -> modals + About
      await tester.tap(find.byKey(const ValueKey('v2_settings_button')).last);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(S.mobSettingsTitle), findsOneWidget);

      await tester.tap(find.byIcon(Icons.help_outline_rounded).first);
      await verifySheetClosed('Provider info dialog');

      await tester.tap(find.text(S.mobManualHashes));
      await verifySheetClosed('Manual hashes dialog');

      for (final title in [
        S.mobTurnSubnetsTitle,
        S.mobResourcesTitle,
        S.mobImportExportTitle,
      ]) {
        final finder = find.text(title);
        await tester.scrollUntilVisible(
          finder,
          300,
          scrollable: find.byType(Scrollable).last,
          maxScrolls: 10,
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(finder);
        await verifySheetClosed('Settings modal: $title');
      }

      expect(find.text(S.developerMode), findsNothing);
      expect(find.text(S.mobDiagnosticsTitle), findsOneWidget);

      final guideFinder = find.text(S.mobGuideTitle);
      await tester.scrollUntilVisible(
        guideFinder,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(guideFinder);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('1. ${S.mobGuideVkCallsStep1Title}'), findsOneWidget);
      await tester.tap(find.byType(V2BackButton).last);
      await tester.pump(const Duration(milliseconds: 350));

      final aboutFinder = find.text(S.mobAboutTitle);
      await tester.scrollUntilVisible(
        aboutFinder,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(aboutFinder);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(S.mobWorkedOnProject), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
