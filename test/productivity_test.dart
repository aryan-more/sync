import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/app/providers.dart';
import 'package:sypha_sync/core/draft_gateway.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/history/transcript.dart';
import 'package:sypha_sync/features/productivity/history_sync.dart';
import 'package:sypha_sync/features/productivity/productivity_gateway.dart';
import 'package:sypha_sync/features/workflows/workflow_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'history sync preserves concurrent edits and requires a resolution',
    () async {
      final store = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.db.close);
      final owner = await store.enter('guest');
      final other = await store.enter('other');
      final id = LocalStore.ids.v4();
      final cloud = _HistoryGateway();
      final container = ProviderContainer(
        overrides: [
          storageProvider.overrideWith((_) async => store),
          productivityGatewayProvider.overrideWith((_, _) => cloud),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sessionProvider).open(store, owner, asGuest: true);
      await store.save(
        owner: owner,
        id: id,
        raw: 'Raw words',
        text: 'Approved meeting',
        meeting: true,
        duration: const Duration(minutes: 4),
      );
      await store.save(
        owner: other,
        id: LocalStore.ids.v4(),
        raw: 'Private',
        text: 'Private',
      );
      final sync = container.read(historySyncProvider);
      await sync.sync();
      expect(cloud.records.single['text'], 'Approved meeting');
      cloud.edit('Cloud decision');
      await store.save(
        owner: owner,
        id: id,
        raw: 'Raw words',
        text: 'Local decision',
      );
      await expectLater(sync.sync(), throwsA(isA<HistoryConflict>()));
      expect((await store.history(owner)).single.text, 'Local decision');
      await sync.sync(download: true);
      final meeting = (await store.history(owner)).single;
      expect(meeting.text, 'Cloud decision');
      expect(meeting.raw, 'Raw words');
      expect(meeting.duration, const Duration(minutes: 4));
      expect(meeting.meeting, true);
      expect((await store.history(other)).single.text, 'Private');
    },
  );

  test('advanced search matches raw and edited text, date and type', () {
    final call = Transcript(
      id: 'sample',
      raw: 'Apollo date is Tuesday',
      text: 'Apollo date confirmed',
      updated: DateTime(2026, 12, 12),
      created: DateTime(2026, 12, 8),
      meeting: true,
    );
    expect(
      matchesTranscript(
        call,
        'is:meeting after:2026-12-08 "date is" -cancelled',
      ),
      true,
    );
    expect(matchesTranscript(call, 'is:edited Apollo confirmed'), true);
    expect(matchesTranscript(call, 'before:2026-12-08'), false);
    expect(matchesTranscript(call, 'after:2026-12-12'), false);
    expect(matchesTranscript(call, '-tuesday'), false);
  });

  test(
    'saved workflow steps retain order and stay in their owner workspace',
    () async {
      final store = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.db.close);
      final local = WorkflowStore(store.db, await store.enter('guest'));
      final other = WorkflowStore(store.db, await store.enter('other'));
      final plan = offlinePlan(
        'Add task: review the plan, then add note: share the decision',
        DateTime(2026, 12, 8),
      );
      expect(plan.map((item) => item.kind), [ActionKind.task, ActionKind.note]);
      await local.saveTemplate('Review', plan);
      expect(
        (await local.templates()).single.actions.map((item) => item.kind),
        [ActionKind.task, ActionKind.note],
      );
      expect(await other.templates(), isEmpty);
      expect(await local.history(), isEmpty);
    },
  );
}

class _HistoryGateway extends DraftGateway {
  _HistoryGateway()
    : super(
        Uri.https('history.example.test', '/v1/productivity/history'),
        'fixture',
      );
  int revision = 0;
  List<Map<String, Object?>> records = [];

  void edit(String value) {
    records.single['text'] = value;
    revision++;
  }

  @override
  Future<Object?> post(Map<String, Object?> payload) async {
    if (payload['operation'] == 'write') {
      expect(payload['revision'], revision);
      records = (payload['records'] as List)
          .map((item) => Map<String, Object?>.of(item as Map<String, Object?>))
          .toList();
      revision++;
      return {'revision': revision, 'records': []};
    }
    return {'revision': revision, 'records': records};
  }
}
