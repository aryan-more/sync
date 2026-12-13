import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:uuid/uuid.dart';
import '../test/support/workspace_flow.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'guest capture to durable history with native storage and clipboard',
    (tester) async {
      final path = '${await getDatabasesPath()}/phase1-${const Uuid().v4()}.db';
      var store = await LocalStore.open(path: path);
      try {
        await workspaceFlow(tester, store);
        await store.db.close();
        store = await LocalStore.open(path: path);
        final owner = await store.returningGuest();
        final call = (await store.history(owner!)).single;
        expect(call.raw, 'Call the team on Monday');
        expect(call.text, 'Call the team on Tuesday.');
      } finally {
        await store.db.close();
        await deleteDatabase(path);
      }
    },
  );
}
