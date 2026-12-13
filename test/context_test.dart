import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/context/context_store.dart';
import 'package:sypha_sync/features/writing_assistant/writer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'project terms surface relevant context and never add unrelated notes',
    () {
      const informal = ContextEntry(
        'a',
        'Weekend',
        'Meet Rahul',
        kind: ContextKind.note,
        source: 'Manual',
      );
      const relevant = ContextEntry(
        'b',
        'Apollo brief',
        'Launch plan',
        project: 'Apollo',
        kind: ContextKind.note,
        source: 'Manual',
      );
      expect(rankContext([informal, relevant], 'Apollo launch'), [relevant]);
      expect(rankContext([informal, relevant], 'nonexistent'), isEmpty);
    },
  );

  test(
    'context stays in its own workspace and account; expired notes are excluded from reuse',
    () async {
      final db = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.db.close);
      final owner = ContextStore(db.db, await db.enter('guest'));
      final other = ContextStore(db.db, await db.enter('other'));
      final personal = (await owner.workspaces()).single;
      final work = await owner.addWorkspace('Work');
      final expired = ContextEntry(
        'b',
        'Launch',
        'Retired target',
        kind: ContextKind.note,
        source: 'Manual',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      const live = ContextEntry(
        'a',
        'Brief',
        'Meeting tomorrow',
        kind: ContextKind.note,
        source: 'Manual',
      );
      await owner.save(work, expired);
      await owner.save(work, live);
      expect(await owner.entries(work), hasLength(2));
      expect(
        (await owner.entries(work, hideExpired: true)).single.title,
        'Brief',
      );
      expect(await owner.entries(personal.id), isEmpty);
      expect(await other.entries(work), isEmpty);
      await expectLater(
        other.save(work, live),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test('the writing request sends only explicitly supplied sources', () {
    const rewrite = WritingRequest(
      source: 'Please rewrite',
      action: WritingAction.rewrite,
      format: DraftFormat.email,
      editingRequest: 'Be concise',
    );
    expect(rewrite.toJson().containsKey('context'), false);
    const contextual = WritingRequest(
      source: 'Please rewrite',
      action: WritingAction.rewrite,
      format: DraftFormat.email,
      context: [(source: 'Approved', text: 'Meeting at noon')],
    );
    expect(contextual.toJson()['context'], [
      {'source': 'Approved', 'text': 'Meeting at noon'},
    ]);
  });
}
