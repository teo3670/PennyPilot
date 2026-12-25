import 'dart:io';

import 'package:isar_community/isar.dart';

/// Load Isar's native library, downloading it once on a clean checkout.
///
/// Test files run in parallel processes. Without the lock, one can load the
/// library while another is still writing it and crash with SIGBUS.
Future<void> initializeIsarForTests() async {
  final folder = await Directory('.dart_tool').create(recursive: true);
  final lock =
      await File('${folder.path}/isar_core.lock').open(mode: FileMode.append);
  // The widget test binding answers every HTTP request with status 400.
  final overrides = HttpOverrides.current;
  try {
    await lock.lock(FileLock.blockingExclusive);
    HttpOverrides.global = null;
    await Isar.initializeIsarCore(download: true);
  } finally {
    HttpOverrides.global = overrides;
    await lock.close();
  }
}
