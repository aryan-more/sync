import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  test(
    'v1 history upgrades without data loss and undo persists with the draft',
    () async {
      final factory = databaseFactoryFfiNoIsolate;
      final dir = await Directory.systemTemp.createTemp('sypha-v1');
      final path = '${dir.path}/migration.db';
      final sql = await rootBundle.loadString(
        'assets/migrations/001_foundation.sql',
      );
      final old = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            for (final stmt
                in sql.split(';').where((stmt) => stmt.trim().isNotEmpty)) {
              await db.execute(stmt);
            }
          },
        ),
      );
      final owner = await LocalStore(old).enter('guest');
      await LocalStore(old).save(
        owner: owner,
        id: 'old',
        raw: 'Monday, actually Tuesday',
        text: 'Previous draft',
      );
      await old.close();
      final store = await LocalStore.open(factory: factory, path: path);
      try {
        expect((await store.history(owner)).single.cleanupUndo, isEmpty);
        const revision = (before: 'Previous draft', after: 'Polished draft');
        await store.save(
          owner: owner,
          id: 'old',
          raw: '',
          text: revision.after,
          undo: [revision],
        );
        final saved = (await store.history(owner)).single;
        expect(saved.cleanupUndo, [revision]);
        expect(saved.raw, 'Monday, actually Tuesday');
        final other = await store.enter('other');
        expect(await store.history(other), isEmpty);
        await store.save(
          owner: owner,
          id: 'old',
          raw: '',
          text: revision.before,
          undo: [],
        );
        expect((await store.history(owner)).single.cleanupUndo, isEmpty);
      } finally {
        await store.db.close();
        await dir.delete(recursive: true);
      }
    },
  );
  test('migration, offline reopen, retry, edits, and user isolation', () async {
    final dir = await Directory.systemTemp.createTemp('sypha-store');
    final path = '${dir.path}/test.db';
    final factory = databaseFactoryFfiNoIsolate;
    var store = await LocalStore.open(factory: factory, path: path);
    try {
      expect(await store.returningGuest(), isNull);
      final owner = await store.enter('guest');
      expect(await store.enter('guest'), owner);
      final other = await store.enter('issuer/sub');
      final id = LocalStore.ids.v4();
      Future<void> save(String text, String user) => store.save(
        owner: user,
        id: id,
        raw: "Monday, actually Tuesday",
        text: text,
        duration: const Duration(seconds: 15),
      );
      await save('Tuesday', owner);
      await Future.wait([
        save('Tuesday morning', owner),
        save('Tuesday morning', owner),
      ]);
      expect(await store.history(other), isEmpty);
      await expectLater(
        save('foreign edit', other),
        throwsA(isA<DatabaseException>()),
      );
      expect(await store.db.query('audio_sessions'), hasLength(1));
      await expectLater(save('   ', owner), throwsFormatException);
      await store.setTheme(owner, 'dark');
      await store.db.close();
      store = await LocalStore.open(factory: factory, path: path);
      expect(await store.returningGuest(), owner);
      expect(await store.theme(owner), 'dark');
      final call = (await store.history(owner)).single;
      expect(call.raw, 'Monday, actually Tuesday');
      expect(call.text, 'Tuesday morning');
      await store.signOut(owner);
      expect(await store.returningGuest(), isNull);
    } finally {
      await store.db.close();
      await dir.delete(recursive: true);
    }
  });
}
