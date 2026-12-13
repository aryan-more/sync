import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sypha_sync/app/providers.dart';
import 'package:sypha_sync/features/writing_assistant/composer.dart';
import 'package:sypha_sync/features/writing_assistant/writer.dart';

class TestWriter implements Writer {
  WritingRequest? request;
  @override
  bool get available => true;
  @override
  Future<List<Draft>> write(WritingRequest request) async {
    this.request = request;
    return [
      (title: 'Meeting update', body: 'Hi Rahul, the meeting is tomorrow.'),
      (
        title: 'New meeting time',
        body: 'Rahul, we moved the meeting to tomorrow.',
      ),
    ];
  }
}

void main() {
  testWidgets(
    'composes two email drafts, preserves edits between versions, and copies the selected draft',
    (tester) async {
      tester.view.physicalSize = const Size(480, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final writer = TestWriter();
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [writerProvider.overrideWithValue(writer)],
          child: const MaterialApp(home: Composer()),
        ),
      );
      await tester.pumpAndSettle();
      final instruction = find.widgetWithText(
        TextField,
        'What should the draft say?',
      );
      await tester.enterText(
        instruction,
        'Tell Rahul the meeting moved to tomorrow.',
      );
      await tester.tap(find.text('Message'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Email').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Generate drafts'));
      await tester.tap(find.text('Generate drafts'));
      await tester.pumpAndSettle();
      expect(writer.request!.action, WritingAction.compose);
      expect(writer.request!.format, DraftFormat.email);
      expect(writer.request!.versions, 2);
      expect(writer.request!.creative, false);
      final draft = find.widgetWithText(TextField, 'Draft');
      await tester.ensureVisible(draft);
      await tester.enterText(
        draft,
        'Hi Rahul, tomorrow’s meeting is confirmed.',
      );
      await tester.ensureVisible(find.text('Version 2'));
      await tester.tap(find.text('Version 2'));
      await tester.pumpAndSettle();
      expect(
        find.text('Rahul, we moved the meeting to tomorrow.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Version 1'));
      await tester.pumpAndSettle();
      expect(
        find.text('Hi Rahul, tomorrow’s meeting is confirmed.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Copy draft'));
      await tester.tap(find.text('Copy draft'));
      await tester.pumpAndSettle();
      expect(
        copied,
        'Meeting update\n\nHi Rahul, tomorrow’s meeting is confirmed.',
      );
    },
  );
}
