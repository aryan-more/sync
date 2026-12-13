import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/offline/privacy_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final cipher = OfflineCipher(() async => SecretKey(List.filled(32, 7)));

  test(
    'local-only policy disables cloud speech even when provider preference is on',
    () {
      const preferences = PrivacySettings(
        localOnly: true,
        cloudSpeech: true,
        autoSync: true,
      );
      final decoded = PrivacySettings.decode(preferences.encode());
      expect(decoded.canSendAudio, false);
      expect(decoded.copyWith(localOnly: false).canSendAudio, true);
    },
  );

  test(
    'AES-GCM rejects audio moved to another workspace or modified on disk',
    () async {
      final source = utf8.encode('Example audio fixture');
      final encrypted = await cipher.encrypt(source, 'owner:id');
      expect(encrypted, isNot(equals(source)));
      expect(await cipher.decrypt(encrypted, 'owner:id'), source);
      await expectLater(
        cipher.decrypt(encrypted, 'other:id'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      encrypted[encrypted.length - 1] ^= 0xff;
      await expectLater(
        cipher.decrypt(encrypted, 'owner:id'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    },
  );

  test(
    'offline queue claims once, saves a transcript atomically and exports without encrypted audio',
    () async {
      final db = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.db.close);
      final owner = await db.enter('guest');
      final other = await db.enter('other');
      final queue = PrivacyStore(db.db, owner, cipher);
      final second = PrivacyStore(db.db, other, cipher);
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      await queue.enqueue(bytes);
      await second.enqueue(bytes);
      final id = (await queue.queued()).single.id;
      expect((await queue.export()).contains('ciphertext'), false);
      expect(await second.claim(id), isNull);
      final shipments = await Future.wait([queue.claim(id), queue.claim(id)]);
      expect(shipments.whereType<String>().single, base64Encode(bytes));
      expect(await queue.saveResult(id, 'Transcript recovered'), true);
      expect(await queue.saveResult(id, 'duplicate'), false);
      expect((await db.history(owner)).single.text, 'Transcript recovered');
      await queue.deleteWorkspace();
      expect(await db.returningGuest(), isNull);
      expect(await db.history(owner), isEmpty);
      expect(await second.queued(), hasLength(1));
    },
  );
}
