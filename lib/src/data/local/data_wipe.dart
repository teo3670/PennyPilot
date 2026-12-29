import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../services/secure_storage_service.dart';
import '../../services/subscription_background_service.dart';
import 'vault.dart';

/// Thrown when some data is still on the device after a wipe.
class IncompleteWipe implements Exception {
  final List<String> failed;
  const IncompleteWipe(this.failed);
  @override
  String toString() => 'IncompleteWipe(${failed.join(', ')})';
}

/// Deletes everything the app has stored on this device.
///
/// [request] writes a marker that [run] removes last. If the app is closed
/// halfway, the next launch sees the marker and finishes the job before it
/// opens a database.
abstract final class DataWipe {
  static const _databases = [
    'objects.cipher',
    'pennypilot_v2.db',
    'pennypilot.sqlite',
    'pennypilot.db',
    'default.isar',
  ];
  static const _suffixes = [
    '',
    '-wal',
    '-shm',
    '-journal',
    '-lck',
    '.lock',
    '.encrypting',
    '.encrypting-journal',
  ];
  static final _exports =
      RegExp(r'^(pennypilot_transactions(_\d+)?\.csv|sample_receipt\.png)$');

  static Future<File> _marker() async =>
      File(p.join((await getApplicationSupportDirectory()).path, 'wipe'));

  static Future<bool> isPending() async => (await _marker()).exists();

  static Future<void> request() async {
    final marker = await _marker();
    await marker.create(recursive: true);
  }

  static Future<void> cancel() async => _delete(await _marker());

  /// Every database must be closed first. Runs all steps even if one fails,
  /// then throws [IncompleteWipe] and keeps the marker so it can run again.
  ///
  /// [ownsCache] is true where the system gives each app a private cache folder.
  /// Elsewhere it is shared, so only files with known names are deleted.
  static Future<void> run({@visibleForTesting bool? ownsCache}) async {
    final failed = <String>[];
    Future<void> step(String name, Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        debugPrint('Wipe step "$name" failed (${error.runtimeType})');
        failed.add(name);
      }
    }

    await _stopBackgroundTask();
    await step('databases', () async {
      final folder = await getApplicationDocumentsDirectory();
      for (final name in _databases) {
        for (final suffix in _suffixes) {
          await _delete(File(p.join(folder.path, '$name$suffix')));
        }
      }
      // Only once the files are gone. The app cannot start with an encrypted
      // file and no key.
      if (Platform.isAndroid) await Vault.forget();
    });
    await _signOutOfGoogle();
    await step('settings', () async {
      if (!await (await SharedPreferences.getInstance()).clear()) {
        throw StateError('Settings were not cleared');
      }
    });
    await step('cache',
        () => _clearCache(ownsCache ?? (Platform.isAndroid || Platform.isIOS)));
    if (Platform.isAndroid) await step('home screen', _clearHomeScreen);
    // The Linux plugin crashes the whole app when there is no keyring. Clear
    // the marker first so that the next launch does not crash as well.
    if (Platform.isLinux) await cancel();
    await step('accounts', SecureStorageService.storage.deleteAll);

    if (failed.isNotEmpty) {
      await request();
      throw IncompleteWipe(failed);
    }
    await cancel();
  }

  static Future<void> _stopBackgroundTask() async {
    try {
      await Workmanager().cancelByUniqueName(subscriptionTaskName);
    } catch (_) {
      // Not available on desktop. The task also checks the marker itself.
    }
  }

  static Future<void> _signOutOfGoogle() async {
    try {
      await GoogleSignIn().signOut().timeout(const Duration(seconds: 10));
    } catch (_) {
      // The app keeps no Google credentials itself, and Play Services may be
      // missing or offline.
    }
  }

  /// Holds receipt photos and copies of shared or picked files.
  static Future<void> _clearCache(bool ownsCache) async {
    final folders = [
      await getTemporaryDirectory(),
      if (Platform.isIOS) Directory.systemTemp,
    ];
    for (final folder in folders) {
      if (!await folder.exists()) continue;
      for (final entry in await folder.list(followLinks: false).toList()) {
        if (ownsCache ||
            entry is File && _exports.hasMatch(p.basename(entry.path))) {
          await _delete(entry);
        }
      }
    }
  }

  static Future<void> _clearHomeScreen() async {
    const channel = MethodChannel('pennypilot/home');
    await channel.invokeMethod<void>('renewals', <String>[]);
    await channel.invokeMethod<void>('publish', <String, String>{});
  }

  static Future<void> _delete(FileSystemEntity entry) async {
    try {
      await entry.delete(recursive: true);
    } on PathNotFoundException {
      // Already gone.
    }
  }
}
