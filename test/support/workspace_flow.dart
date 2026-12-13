import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sypha_sync/app/app.dart';
import 'package:sypha_sync/app/providers.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/modes/mode_store.dart';
import 'package:sypha_sync/features/snippets/snippet_store.dart';
import 'package:sypha_sync/features/workflows/workflows_view.dart';
import 'scripted_speech.dart';

Future<void> workspaceFlow(WidgetTester tester, LocalStore store) async {
  final speech = ScriptedSpeech();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storageProvider.overrideWith((_) async => store),
        speechProvider.overrideWithValue(speech),
      ],
      child: const SyphaApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue as guest'));
  await tester.pumpAndSettle();
  expect(find.text('Your first call will show up here'), findsOneWidget);
  await tester.tap(find.text('Start recording').last);
  await tester.pumpAndSettle();
  expect(speech.starts, 0);
  await tester.tap(find.byTooltip('Start microphone'));
  await tester.pumpAndSettle();
  speech.words('Call the team');
  await tester.pump();
  expect(find.text('Call the team'), findsOneWidget);
  await tester.tap(find.text('Pause'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Resume'));
  await tester.pumpAndSettle();
  speech.words('on Monday');
  await tester.tap(find.text('Stop and edit'));
  await tester.pumpAndSettle();
  expect(find.text('Call the team on Monday'), findsOneWidget);
  await tester.enterText(find.byType(TextField), 'Call the team on Tuesday.');
  await tester.tap(find.text('Copy'));
  await tester.pumpAndSettle();
  expect(find.text('Transcript copied'), findsOneWidget);
  await tester.tap(find.text('Save transcript'));
  await tester.pumpAndSettle();
  final savedRow = find.widgetWithText(ListTile, 'Call the team on Tuesday.');
  for (
    var attempt = 0;
    attempt < 50 && savedRow.evaluate().isEmpty;
    attempt++
  ) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(savedRow, findsOneWidget);
  await tester.pumpAndSettle();
  await tester.tap(savedRow);
  await tester.pumpAndSettle();
  expect(find.text('Edit transcript'), findsOneWidget);
  await tester.enterText(
    find.byType(TextField),
    'um, i i need to meet John on Monday, actually Tuesday.',
  );
  await tester.tap(find.text('Polish'));
  await tester.pumpAndSettle();
  expect(find.text('Raw transcript'), findsOneWidget);
  await tester.tap(find.text('Generate preview'));
  await tester.pumpAndSettle();
  expect(find.text('I need to meet John on Tuesday.'), findsOneWidget);
  await tester.tap(find.text('Apply'));
  await tester.pumpAndSettle();
  expect(find.text('I need to meet John on Tuesday.'), findsOneWidget);
  await tester.tap(find.text('Undo polish'));
  await tester.pumpAndSettle();
  expect(
    find.text('um, i i need to meet John on Monday, actually Tuesday.'),
    findsOneWidget,
  );
  await tester.enterText(find.byType(TextField), 'Unsaved edit');
  await tester.tap(find.byTooltip('Close'));
  await tester.pumpAndSettle();
  expect(find.text('Discard unsaved changes?'), findsOneWidget);
  await tester.tap(find.text('Discard'));
  await tester.pumpAndSettle();
  expect(find.text('Call the team on Tuesday.'), findsOneWidget);
  await tester.tap(find.byTooltip('Switch theme'));
  await tester.pumpAndSettle();
  final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
  expect(app.themeMode, ThemeMode.dark);
  final command = find.widgetWithText(
    TextField,
    'Search calls or enter a command',
  );
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'search missing');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  expect(find.text('No calls match your search.'), findsOneWidget);
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'settings');
  expect(tester.widget<TextField>(command).controller!.text, 'settings');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  expect(find.text('Appearance'), findsOneWidget);
  if (find.byTooltip('Back').evaluate().isNotEmpty) {
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('No calls match your search.'), findsOneWidget);
    await tester.tap(find.byTooltip('Forward'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
  }
  await tester.tap(find.text('Personalization'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Use personalization'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Custom words and names'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'Sypha Sync\nOpenAI');
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
  expect(find.text('2 saved terms'), findsOneWidget);
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
  expect(find.text('Appearance'), findsOneWidget);
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'write');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  expect(find.text('Writing assistant'), findsOneWidget);
  await tester.tap(find.text('Dictate instruction'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Start microphone'));
  await tester.pumpAndSettle();
  speech.words('Tell Rahul the meeting moved.');
  await tester.tap(find.text('Stop and edit'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Use instruction'));
  await tester.pumpAndSettle();
  expect(find.text('Tell Rahul the meeting moved.'), findsOneWidget);
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'modes');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('New mode'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Name'),
    'Engineering notes',
  );
  await tester.tap(find.text('Save mode'));
  await tester.pumpAndSettle();
  final modeOwner = (await store.returningGuest())!;
  expect(
    (await ModeStore(store.db, modeOwner).read()).library.custom.single.name,
    'Engineering notes',
  );
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'snippets');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('New snippet'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Name'),
    'Email sign-off',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Template text'),
    'Best regards',
  );
  await tester.tap(find.text('Save snippet'));
  await tester.pumpAndSettle();
  expect(
    (await SnippetStore(store.db, modeOwner).load()).single.body,
    'Best regards',
  );
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'settings');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Languages'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Use system language'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose a language').last);
  await tester.pumpAndSettle();
  expect(find.text('English (US)'), findsOneWidget);
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'knowledge');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add note'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Title'),
    'Apollo update',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Context text'),
    'Launch is tomorrow.',
  );
  await tester.tap(find.text('Save context'));
  await tester.pumpAndSettle();
  expect(find.text('Apollo update'), findsOneWidget);
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'memory');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('New memory'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Title'),
    'Apollo launch',
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Memory text'),
    'Launch is tomorrow.',
  );
  await tester.tap(find.text('Save memory'));
  await tester.pumpAndSettle();
  expect(find.text('Apollo launch'), findsOneWidget);
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'workflows');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  final request = find.widgetWithText(TextField, 'What should happen?');
  await tester.enterText(
    request,
    'Create task: review the proposal and then add note: share decisions',
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Plan workflow'));
  await tester.pumpAndSettle();
  expect(find.text('Review proposed actions'), findsOneWidget);
  final workflowList = find.descendant(
    of: find.byType(WorkflowsView),
    matching: find.byType(ListView),
  );
  await tester.scrollUntilVisible(
    find.text('Review and confirm'),
    120,
    scrollable: find
        .descendant(of: workflowList, matching: find.byType(Scrollable))
        .first,
  );
  await tester.ensureVisible(find.text('Review and confirm'));
  await tester.tap(find.text('Review and confirm'));
  await tester.pumpAndSettle();
  expect(find.text('Confirm workflow'), findsOneWidget);
  await tester.tap(find.text('Run confirmed actions'));
  await tester.pumpAndSettle();
  expect(find.text('Completed 2 actions.'), findsOneWidget);
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'insights');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  expect(find.text('Saved transcripts'), findsOneWidget);
  expect(find.text('Transcripts per day'), findsOneWidget);
  await tester.tap(command);
  await tester.pumpAndSettle();
  await tester.enterText(command, 'meetings');
  await tester.tap(find.byTooltip('Run command'));
  await tester.pumpAndSettle();
  expect(find.text('Import meeting'), findsOneWidget);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
}
