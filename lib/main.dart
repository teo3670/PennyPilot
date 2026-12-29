import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:pennypilot/src/app.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/data/local/data_wipe.dart';
import 'package:pennypilot/src/data/local/database_service.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:workmanager/workmanager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pennypilot/src/services/update_service.dart';
import 'package:pennypilot/src/presentation/screens/settings/wipe_screen.dart';

import 'src/services/subscription_background_service.dart';

Future<void> _scheduleBackgroundTasks() async {
  try {
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      subscriptionTaskName,
      'subscription-intelligence-task',
      frequency: const Duration(hours: 12),
    );
  } catch (error) {
    debugPrint('Background scheduling failed (${error.runtimeType})');
  }
}

/// Deletes all data, then starts the app again as if newly installed. [close]
/// releases what the running app holds. It is null when finishing a wipe that
/// was interrupted, because nothing is open yet.
void _wipe({Locale? locale, Future<void> Function()? close}) {
  runApp(WipeApp(
    locale: locale,
    wipe: () async {
      await close?.call();
      close = null;
      await DataWipe.run();
    },
    onFinished: _start,
  ));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _start();
}

Future<void> _start() async {
  bool localOnly = false;
  var stage = 'opening the database';
  try {
    if (await DataWipe.isPending()) {
      _wipe();
      return;
    }
    final isar = await DatabaseService().db;
    stage = 'loading settings';
    final prefs = await SharedPreferences.getInstance();
    localOnly = prefs.getBool('isLocalOnlyMode') ?? false;
    stage = 'starting services';
    late final ProviderContainer container;
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        isarProvider.overrideWithValue(isar),
        startWipeProvider.overrideWithValue((locale) => _wipe(
              locale: locale,
              close: () async {
                if (container.exists(appDatabaseProvider)) {
                  await container.read(appDatabaseProvider).close();
                }
                container.dispose();
                await isar.close();
              },
            )),
      ],
    );
    await container.read(startupServiceProvider).initializeApp();

    runApp(UncontrolledProviderScope(
      container: container,
      child: const PennyPilotApp(),
    ));
  } catch (error, stack) {
    // Don't display exception messages that may contain private data.
    debugPrint('Startup failed while $stage (${error.runtimeType})\n$stack');
    runApp(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'PennyPilot had trouble $stage. Close the app and try again. '
              'Avoid clearing storage or uninstalling, as this can erase your data.',
            ),
          ),
        ),
      ),
    ));
    return;
  }

  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_scheduleBackgroundTasks());
    if (localOnly) return;
    unawaited(UpdateService().checkForUpdates().then<void>(
          (_) {},
          onError: (Object _) {},
        ));
  });
}
