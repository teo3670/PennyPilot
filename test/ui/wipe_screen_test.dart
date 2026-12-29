import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pennypilot/src/data/local/data_wipe.dart';
import 'package:pennypilot/src/localization/generated/app_localizations.dart';
import 'package:pennypilot/src/presentation/providers/backup_provider.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/screens/settings/privacy_security_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/wipe_screen.dart';
import 'package:pennypilot/src/services/backup_service.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  final String root;
  _Paths(this.root);
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _Backup extends Mock implements BackupService {}

/// File access needs real time, while widget callbacks need fake time.
Future<void> _pumpUntil(WidgetTester tester, Completer<void> done) async {
  for (var i = 0; i < 100 && !done.isCompleted; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  expect(done.isCompleted, true);
}

void main() {
  late Directory root;
  late PathProviderPlatform original;
  setUp(() {
    root = Directory.systemTemp.createTempSync('pilot-wipe-ui');
    original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
  });
  tearDown(() {
    PathProviderPlatform.instance = original;
    root.deleteSync(recursive: true);
  });

  testWidgets('Confirming marks the wipe and hands over with the language',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final started = Completer<Locale>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        backupServiceProvider.overrideWithValue(_Backup()),
        startWipeProvider.overrideWithValue(started.complete),
      ],
      child: const MaterialApp(
        locale: Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PrivacySecurityScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Nukleares Löschen'), 200);
    await tester.tap(find.text('Nukleares Löschen'));
    await tester.pumpAndSettle();
    expect(started.isCompleted, false);

    await tester.tap(find.text('ALLES LÖSCHEN'));
    await _pumpUntil(tester, started);
    expect(await started.future, const Locale('de'));
    expect(await tester.runAsync(DataWipe.isPending), true);
  });

  testWidgets('Reports success only after the wipe and then restarts',
      (tester) async {
    final wipe = Completer<void>();
    var restarts = 0;
    await tester.pumpWidget(WipeApp(
        locale: const Locale('en'),
        wipe: () => wipe.future,
        onFinished: () async => restarts++));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('All data has been wiped.'), findsNothing);

    wipe.complete();
    await tester.pumpAndSettle();
    expect(find.text('All data has been wiped.'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(restarts, 1);
  });

  testWidgets('A failure can be retried or left without wiping later',
      (tester) async {
    var attempts = 0;
    final restarted = Completer<void>();
    await tester.runAsync(DataWipe.request);
    await tester.pumpWidget(WipeApp(
        locale: const Locale('en'),
        wipe: () async {
          attempts++;
          throw const IncompleteWipe(['cache']);
        },
        onFinished: () async => restarted.complete()));
    await tester.pumpAndSettle();
    expect(find.text('All data has been wiped.'), findsNothing);
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);

    expect(await tester.runAsync(DataWipe.isPending), true);
    await tester.tap(find.text('Continue'));
    await _pumpUntil(tester, restarted);
    expect(await tester.runAsync(DataWipe.isPending), false);
  });
}
