import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sypha_sync/features/recording/studio.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native speech reaches the editable transcript',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: Studio())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Start microphone'));
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      var listening = false;
      final phrase = find.textContaining(
        RegExp('Tuesday', caseSensitive: false),
      );
      while (DateTime.now().isBefore(deadline) && phrase.evaluate().isEmpty) {
        await tester.pump(const Duration(milliseconds: 100));
        if (!listening && find.text('Recording').evaluate().isNotEmpty) {
          listening = true;
          debugPrint(
            'Microphone ready. Say "The meeting starts on Tuesday morning."',
          );
        }
        if (find.text('Paused').evaluate().isNotEmpty) break;
      }
      await tester.pump();
      expect(
        phrase,
        findsOneWidget,
        reason:
            'The English system recognizer must return the spoken word Tuesday.',
      );
      await tester.tap(find.text('Stop and edit'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byType(TextField))
            .controller!
            .text
            .toLowerCase(),
        contains('tuesday'),
      );
    },
    skip: !const bool.fromEnvironment('LIVE_DICTATION'),
  );
}
