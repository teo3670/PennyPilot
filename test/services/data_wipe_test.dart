import 'dart:ffi';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pennypilot/src/data/database/app_database.dart' as drift;
import 'package:pennypilot/src/data/local/data_wipe.dart';
import 'package:pennypilot/src/data/local/database_service.dart';
import 'package:pennypilot/src/data/local/vault.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/services/secure_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/isar_core.dart';

class _Paths extends PathProviderPlatform {
  final String root;
  _Paths(this.root);
  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root, 'docs');
  @override
  Future<String?> getApplicationSupportPath() async => p.join(root, 'support');
  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'cache');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isLinux) {
    open.overrideFor(
        OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
  }

  late Directory root;
  late PathProviderPlatform original;
  File file(String path) => File(p.join(root.path, path));
  List<String> names(String folder) => Directory(p.join(root.path, folder))
      .listSync()
      .map((entry) => p.basename(entry.path))
      .toList()
    ..sort();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pilot-wipe');
    for (final folder in ['docs', 'support', 'cache']) {
      await Directory(p.join(root.path, folder)).create();
    }
    original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() async {
    PathProviderPlatform.instance = original;
    await root.delete(recursive: true);
  });

  test('Deletes real databases and old receipts do not come back', () async {
    await initializeIsarForTests();
    final legacy = sqlite.sqlite3.open(file('docs/pennypilot.db').path);
    legacy.execute('CREATE TABLE receipts(vendor TEXT,amount REAL,date TEXT)');
    legacy.execute("INSERT INTO receipts VALUES('OldShop',14.99,'2025-11-30')");
    legacy.dispose();
    file('docs/taxes.pdf').writeAsStringSync('not ours');

    final isar = await DatabaseService(p.join(root.path, 'docs')).db;
    await isar.writeTxn(() => isar.transactionModels.put(TransactionModel()
      ..merchantName = 'PrivateShop'
      ..amount = 19
      ..date = DateTime.now()
      ..createdAt = DateTime.now()));
    final scans = drift.AppDatabase();
    expect((await scans.select(scans.receipts).getSingle()).vendor, 'OldShop');
    await scans.close();
    await isar.close();

    await DataWipe.request();
    await DataWipe.run(ownsCache: true);

    expect(names('docs'), ['taxes.pdf']);
    final fresh = drift.AppDatabase();
    expect(await fresh.select(fresh.receipts).get(), isEmpty);
    await fresh.close();
    final empty = await DatabaseService(p.join(root.path, 'docs')).db;
    expect(await empty.transactionModels.count(), 0);
    await empty.close();
  });

  test('Deletes encrypted files, leftovers, accounts, settings and photos',
      () async {
    for (final name in [
      'objects.cipher',
      'objects.cipher-journal',
      'pennypilot_v2.db',
      'pennypilot_v2.db-wal',
      'pennypilot.sqlite',
      'pennypilot.db.encrypting',
    ]) {
      file('docs/$name').writeAsStringSync('private');
    }
    file('cache/receipt.jpg').writeAsStringSync('private');
    file('cache/share_plus/pennypilot_transactions.csv')
      ..createSync(recursive: true)
      ..writeAsStringSync('private');
    await SecureStorageService.storage.write(key: 'mail.v1.icloud', value: 'x');
    SharedPreferences.setMockInitialValues(
        {'currencyCode': 'EUR', 'themeMode': 2, 'addedLater': true});

    await DataWipe.request();
    expect(await DataWipe.isPending(), true);
    await DataWipe.run(ownsCache: true);

    expect(await DataWipe.isPending(), false);
    expect(names('docs'), isEmpty);
    expect(names('cache'), isEmpty);
    expect(names('support'), isEmpty);
    expect(await SecureStorageService.storage.readAll(), isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test('Leaves files of other programs alone in a shared cache folder',
      () async {
    for (final name in [
      'pennypilot_transactions.csv',
      'pennypilot_transactions_1700000000000.csv',
      'sample_receipt.png',
      'another_program.csv',
    ]) {
      file('cache/$name').writeAsStringSync('data');
    }
    await DataWipe.run(ownsCache: false);
    expect(names('cache'), ['another_program.csv']);
  });

  test('A failed step does not stop the others and keeps the wipe pending',
      () async {
    PathProviderPlatform.instance = _BrokenCache(root.path);
    file('docs/pennypilot_v2.db').writeAsStringSync('private');
    SharedPreferences.setMockInitialValues({'currencyCode': 'EUR'});
    await DataWipe.request();

    await expectLater(
        DataWipe.run(ownsCache: true),
        throwsA(isA<IncompleteWipe>()
            .having((error) => error.failed, 'failed', ['cache'])));
    expect(await DataWipe.isPending(), true);
    expect(names('docs'), isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);

    PathProviderPlatform.instance = _Paths(root.path);
    await DataWipe.run(ownsCache: true);
    expect(await DataWipe.isPending(), false);
  });

  test('A new database key replaces the old one', () async {
    final before = await Vault.key(root.path);
    expect(await Vault.key(root.path), before);
    await Vault.forget();
    final after = await Vault.key(root.path);
    expect(after, hasLength(64));
    expect(after, isNot(before));
    await Vault.forget();
  });
}

class _BrokenCache extends _Paths {
  _BrokenCache(super.root);
  @override
  Future<String?> getTemporaryPath() async =>
      throw const FileSystemException('unavailable');
}
