import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sypha_sync/features/ai_cleanup/cleanup.dart';
import 'package:sypha_sync/features/ai_cleanup/rewrite_panel.dart';

class UnavailableService implements CloudCleanup {
  var requests = 0;
  @override
  bool get available => true;
  @override
  Future<String> rewrite(
    String source,
    OutputStyle style,
    CleanupIntensity intensity, {
    List<String> preferences = const [],
  }) async {
    requests++;
    throw const CleanupFailure('Service temporarily unavailable');
  }
}

void main() {
  testWidgets(
    'cloud request waits for explicit preview and a failure preserves the draft',
    (tester) async {
      final cloud = UnavailableService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AIRewritePanel(
              original: 'Raw draft',
              draft: 'Edited draft',
              cloud: cloud,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Clean transcription'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Professional').last);
      await tester.pumpAndSettle();
      expect(cloud.requests, 0);
      expect(find.textContaining('sends this draft'), findsOneWidget);
      await tester.tap(find.text('Generate preview'));
      await tester.pumpAndSettle();
      expect(cloud.requests, 1);
      expect(find.text('Service temporarily unavailable'), findsOneWidget);
      expect(find.text('Edited draft'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
      );
    },
  );
}
