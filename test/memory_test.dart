import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/context/context_store.dart';
import 'package:sypha_sync/features/memory/memory_store.dart';

MemoryEntry memory(String id, String title, String body, {DateTime? expiry}) =>
    MemoryEntry(
      ContextEntry(
        id,
        title,
        body,
        kind: ContextKind.memory,
        source: 'Reviewed note',
        expiresAt: expiry,
      ),
      MemoryCategory.project,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'vector search ranks related lexical content and handles large vectors',
    () {
      final chosen = memory('a', 'Apollo', 'Launch tomorrow');
      final other = memory('b', 'Cycling', 'Practice on Friday');
      final items = [
        for (final item in [other, chosen])
          MemoryEntry(
            item.context,
            item.category,
            vector: localEmbedding(item.indexText),
          ),
      ];
      expect(
        searchMemories(items, 'Project Apollo launch').first.context.id,
        'a',
      );
      expect(normalizeEmbedding([1e300, 0]), [1.0, 0.0]);
    },
  );

  test(
    'memory expires within its workspace and cloud vectors invalidate on edits',
    () async {
      final store = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.db.close);
      final owner = await store.enter('guest');
      final other = await store.enter('another');
      final scope = (await ContextStore(store.db, owner).workspaces()).first.id;
      final personal = MemoryStore(store.db, owner);
      expect((await personal.settings()).enabled, false);
      await personal.setSettings((enabled: true, retention: 7));
      expect(await personal.settings(), (enabled: true, retention: 7));
      final active = memory('a', 'Apollo', 'Launch tomorrow');
      await personal.save(scope, [
        active,
        memory(
          'b',
          'Old',
          'Retired note',
          expiry: DateTime.now().subtract(const Duration(days: 1)),
        ),
      ]);
      expect(
        (await personal.load(scope, current: true)).single.context.title,
        'Apollo',
      );
      expect(await MemoryStore(store.db, other).load(scope), isEmpty);
      await personal.index(scope, active, (model: 'test', vector: [1, 0]));
      expect((await personal.load(scope, current: true)).single.model, 'test');
      await personal.save(scope, [memory('a', 'Apollo', 'Launch next week')]);
      expect((await personal.load(scope, current: true)).single.model, isNull);
      await expectLater(
        personal.index(scope, active, (model: 'test', vector: [1, 0])),
        throwsStateError,
      );
      expect(await personal.purgeExpired(scope), 1);
      expect(await personal.load(scope), hasLength(1));
    },
  );
}
