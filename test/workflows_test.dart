import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/workflows/workflow_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'offline voice plans a tomorrow reminder in local time without executing it',
    () {
      final result = offlinePlan(
        'Remind me to call Rahul tomorrow at 10 AM.',
        DateTime(2030, 1, 5, 20),
      );
      expect(result.single.kind, ActionKind.reminder);
      expect(result.single.title, 'call Rahul');
      expect(
        WorkflowAction.date(result.single.start),
        DateTime(2030, 1, 6, 10),
      );
      expect(offlinePlan('Delete all tasks', DateTime.now()), isEmpty);
      expect(
        localTimestamp(DateTime.utc(2030, 1, 5)),
        '2030-01-05T00:00:00.000Z',
      );
    },
  );

  test(
    'invalid times and incompatible provider actions are blocked before execution',
    () {
      final now = DateTime(2030, 1, 5, 20);
      expect(
        () => offlinePlan('Remind me to call Rahul tomorrow at 19 PM.', now),
        throwsFormatException,
      );
      expect(
        () => const WorkflowAction(
          'a',
          ActionKind.event,
          'Meeting',
        ).validated(now),
        throwsFormatException,
      );
      expect(
        () => const WorkflowAction(
          'a',
          ActionKind.note,
          'Note',
          provider: ActionProvider.slack,
        ).validated(now),
        throwsFormatException,
      );
    },
  );

  test(
    'confirmation and idempotent local notification scheduling are enforced',
    () async {
      final db = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.db.close);
      final owner = WorkflowStore(db.db, await db.enter('guest'));
      final other = WorkflowStore(db.db, await db.enter('other'));
      var schedules = 0;
      const channel = MethodChannel('app.syphasync/reminders');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'schedule');
            schedules++;
            return true;
          });
      final now = DateTime.now();
      final reminder = WorkflowAction(
        'reminder',
        ActionKind.reminder,
        'Call Rahul',
        start: now.add(const Duration(days: 1)).toIso8601String(),
      ).validated(now);
      const api = WorkflowApi(null, null);
      await expectLater(
        owner.execute(reminder, api, confirmed: false),
        throwsStateError,
      );
      expect(schedules, 0);
      expect(await owner.execute(reminder, api, confirmed: true), 'completed');
      expect(await owner.execute(reminder, api, confirmed: true), 'completed');
      expect(schedules, 1);
      expect((await owner.history()).single.action.title, 'Call Rahul');
      expect(await other.history(), isEmpty);
    },
  );
}
