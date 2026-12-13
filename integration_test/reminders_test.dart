import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native reminder can be scheduled and canceled',
    (_) async {
      const channel = MethodChannel('app.syphasync/reminders');
      const identifier = 'isolated-reminder-test';
      try {
        final result = await channel.invokeMethod<bool>('schedule', {
          'id': identifier,
          'title': 'Test reminder',
          'body': 'Integration test fixture',
          'when': DateTime.now()
              .add(const Duration(days: 1))
              .millisecondsSinceEpoch,
        });
        expect(
          result,
          true,
          reason: 'Grant notifications on the isolated test device first.',
        );
      } finally {
        await channel.invokeMethod<bool>('cancel', {'id': identifier});
      }
    },
    skip: !const bool.fromEnvironment('NOTIFICATION_TEST'),
  );
}
