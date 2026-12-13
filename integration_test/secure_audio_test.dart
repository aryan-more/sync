import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sypha_sync/features/offline/privacy_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('offline audio key persists in the mobile secure store', (
    _,
  ) async {
    final archive = OfflineCipher.mobile();
    final data = await archive.encrypt([7, 23, 80, 12], 'integration:audio');
    final reopened = OfflineCipher.mobile();
    expect(await reopened.decrypt(data, 'integration:audio'), [7, 23, 80, 12]);
  });
}
