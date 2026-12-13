import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/app/app.dart';
import 'package:sypha_sync/app/providers.dart';
import 'package:sypha_sync/core/draft_gateway.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/history/import_call_button.dart';
import 'package:sypha_sync/features/languages/language_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  testWidgets(
    'All calls imports audio after confirmation and still opens TXT',
    (tester) async {
      final store = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.db.close);
      final audio = Uint8List.fromList([0xff, 0xfb, 1, 2]);
      final gateway = _SpeechGateway();
      var file = XFile.fromData(audio, path: 'Standup.MP3');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storageProvider.overrideWith((_) async => store),
            multilingualGatewayProvider.overrideWithValue(gateway),
            callFilePickerProvider.overrideWithValue((groups) async {
              expect(
                groups.single.extensions,
                containsAll(['mp3', 'm4a', 'wav', 'txt']),
              );
              return file;
            }),
          ],
          child: const SyphaApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Continue as guest'));
      await tester.tap(find.text('Continue as guest'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Import a call'));
      await tester.pumpAndSettle();
      expect(find.text('Transcribe audio?'), findsOneWidget);
      expect(gateway.requests, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(gateway.requests, isEmpty);

      await tester.tap(find.text('Import a call'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transcribe'));
      await tester.pumpAndSettle();
      expect(gateway.requests.single['audio'], base64Encode(audio));
      expect(gateway.requests.single['format'], 'mp3');
      expect(
        find.widgetWithText(TextField, 'Imported call transcript.'),
        findsOneWidget,
      );

      final owner = (await store.returningGuest())!;
      expect(await store.history(owner), isEmpty);
      await tester.ensureVisible(find.text('Save transcript'));
      await tester.tap(find.text('Save transcript'));
      await tester.pumpAndSettle();
      expect(
        (await store.history(owner)).single.text,
        'Imported call transcript.',
      );

      gateway.online = false;
      file = XFile.fromData(
        utf8.encode('Existing offline transcript.'),
        path: 'notes.txt',
      );
      await tester.tap(find.text('Import a call'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(TextField, 'Existing offline transcript.'),
        findsOneWidget,
      );
      expect(gateway.requests, hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}

class _SpeechGateway extends DraftGateway {
  _SpeechGateway() : super(null, null);

  final requests = <Map<String, Object?>>[];
  bool online = true;

  @override
  bool get available => online;

  @override
  Future<Object?> post(Map<String, Object?> payload) async {
    requests.add(payload);
    return {'text': 'Imported call transcript.', 'language': 'en'};
  }
}
