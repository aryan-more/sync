import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import '../../core/local_store.dart';
import '../authentication/guest_identity.dart';

class PrivacySettings {
  const PrivacySettings({
    this.localOnly = false,
    this.cloudSpeech = true,
    this.autoSync = false,
    this.syncModes = false,
    this.syncHistory = false,
    this.audioDays = 7,
    this.transcriptDays = 0,
  });
  final bool localOnly, cloudSpeech, autoSync, syncModes, syncHistory;
  final int audioDays, transcriptDays;
  bool get canSendAudio => !localOnly && cloudSpeech;

  factory PrivacySettings.decode(String value) {
    final data = jsonDecode(value) as Map;
    return PrivacySettings(
      localOnly: data['local_only'] == true,
      cloudSpeech: data['cloud_speech'] != false,
      autoSync: data['auto_sync'] == true,
      syncModes: data['sync_modes'] == true,
      syncHistory: data['sync_history'] == true,
      audioDays: const [1, 7, 30].contains(data['audio_days'])
          ? data['audio_days'] as int
          : 7,
      transcriptDays: const [0, 7, 30, 90].contains(data['transcript_days'])
          ? data['transcript_days'] as int
          : 0,
    );
  }

  String encode() => jsonEncode({
    'local_only': localOnly,
    'cloud_speech': cloudSpeech,
    'auto_sync': autoSync,
    'sync_modes': syncModes,
    'sync_history': syncHistory,
    'audio_days': audioDays,
    'transcript_days': transcriptDays,
  });

  PrivacySettings copyWith({
    bool? localOnly,
    bool? cloudSpeech,
    bool? autoSync,
    bool? syncModes,
    bool? syncHistory,
    int? audioDays,
    int? transcriptDays,
  }) => PrivacySettings(
    localOnly: localOnly ?? this.localOnly,
    cloudSpeech: cloudSpeech ?? this.cloudSpeech,
    autoSync: autoSync ?? this.autoSync,
    syncModes: syncModes ?? this.syncModes,
    syncHistory: syncHistory ?? this.syncHistory,
    audioDays: audioDays ?? this.audioDays,
    transcriptDays: transcriptDays ?? this.transcriptDays,
  );
}

final offlineCipherProvider = Provider<OfflineCipher>(
  (ref) => OfflineCipher.mobile(),
);
final privacyStoreProvider = FutureProvider<PrivacyStore?>((ref) async {
  final owner = ref.watch(sessionProvider.select((session) => session.owner));
  if (owner == null) return null;
  final cipher = ref.watch(offlineCipherProvider);
  return PrivacyStore(
    (await ref.watch(storageProvider.future)).db,
    owner,
    cipher,
  );
});
final privacySettingsProvider = FutureProvider<PrivacySettings>(
  (ref) async =>
      await (await ref.watch(privacyStoreProvider.future))?.settings() ??
      const PrivacySettings(),
);

final cloudAccessTokenProvider = Provider<String?>((ref) {
  final policy = ref.watch(privacySettingsProvider).valueOrNull;
  if (policy == null || policy.localOnly) return null;
  return ref.watch(workspaceCredentialProvider);
});

final workspaceCredentialProvider = Provider<String?>((ref) {
  final session = ref.watch(
    sessionProvider.select(
      (value) => (value.owner, value.guest, value.accessToken),
    ),
  );
  final (owner, guest, token) = session;
  if (owner == null || !guest) return token;
  return ref.watch(guestCredentialProvider(owner)).valueOrNull;
});

final offlineQueueProvider = FutureProvider.autoDispose<List<QueuedAudio>>((
  ref,
) async {
  final store = await ref.watch(privacyStoreProvider.future);
  return store == null ? [] : store.queued();
});

final privacyGatewayProvider = Provider<DraftGateway>(
  (ref) => DraftGateway(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_PRIVACY_URL'),
      '/v1/privacy/delete',
    ),
    ref.watch(workspaceCredentialProvider),
    label: 'workspace data service',
  ),
);

class OfflineCipher {
  OfflineCipher(this.key);
  final Future<SecretKey> Function() key;
  final algorithm = AesGcm.with256bits();

  factory OfflineCipher.mobile() {
    const storage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    );
    Future<SecretKey>? pending;
    Future<SecretKey> load() async {
      final saved = await storage.read(key: 'sypha.offline_audio.v1');
      if (saved != null) return SecretKey(base64Decode(saved));
      final generated = await AesGcm.with256bits().newSecretKey();
      await storage.write(
        key: 'sypha.offline_audio.v1',
        value: base64Encode(await generated.extractBytes()),
      );
      return generated;
    }

    return OfflineCipher(() async {
      try {
        return await (pending ??= load());
      } catch (_) {
        pending = null;
        rethrow;
      }
    });
  }

  Future<Uint8List> encrypt(List<int> bytes, String context) async {
    final box = await algorithm.encrypt(
      bytes,
      secretKey: await key(),
      aad: utf8.encode(context),
    );
    return box.concatenation();
  }

  Future<Uint8List> decrypt(Uint8List data, String context) async {
    final box = SecretBox.fromConcatenation(
      data,
      nonceLength: 12,
      macLength: 16,
    );
    return Uint8List.fromList(
      await algorithm.decrypt(
        box,
        secretKey: await key(),
        aad: utf8.encode(context),
      ),
    );
  }
}

typedef QueuedAudio = ({String id, DateTime created, String? error});

class PrivacyStore {
  const PrivacyStore(this.db, this.owner, this.cipher);
  final Database db;
  final String owner;
  final OfflineCipher cipher;

  Future<PrivacySettings> settings() async {
    final rows = await db.query(
      'user_settings',
      columns: ['privacy_settings'],
      where: 'user_id = ?',
      whereArgs: [owner],
    );
    return rows.isEmpty
        ? const PrivacySettings()
        : PrivacySettings.decode(rows.single['privacy_settings'] as String);
  }

  Future<void> storeSettings(PrivacySettings value) async {
    await db.update(
      'user_settings',
      {'privacy_settings': value.encode(), 'updated_at': LocalStore.now},
      where: 'user_id = ?',
      whereArgs: [owner],
    );
  }

  Future<List<QueuedAudio>> queued() async {
    final rows = await db.query(
      'offline_audio',
      columns: ['id', 'created_at', 'error'],
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'created_at',
    );
    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          created: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
          ),
          error: row['error'] as String?,
        ),
    ];
  }

  Future<void> enqueue(Uint8List audio) async {
    if (audio.isEmpty || audio.length > 2000000) {
      throw const FormatException('The recorded segment could not be queued.');
    }
    final id = LocalStore.ids.v4();
    final encrypted = await cipher.encrypt(audio, '$owner:$id');
    await db.insert('offline_audio', {
      'id': id,
      'user_id': owner,
      'ciphertext': encrypted,
      'created_at': LocalStore.now,
    });
  }

  Future<String?> claim(String id, {bool manual = false}) async {
    final row = await db.transaction((txn) async {
      final values = await txn.query(
        'offline_audio',
        where: 'id = ? AND user_id = ?',
        whereArgs: [id, owner],
      );
      final item = values.firstOrNull;
      if (item == null) return null;
      final now = LocalStore.now;
      final previous = item['last_attempt'] as int?;
      final retry = manual && item['error'] != null
          ? 0
          : const Duration(minutes: 2).inMilliseconds;
      if (previous != null && now - previous < retry) return null;
      await txn.update(
        'offline_audio',
        {'last_attempt': now, 'error': null},
        where: 'id = ? AND user_id = ?',
        whereArgs: [id, owner],
      );
      return item;
    });
    if (row == null) return null;
    try {
      return base64Encode(
        await cipher.decrypt(row['ciphertext'] as Uint8List, '$owner:$id'),
      );
    } catch (_) {
      await fail(id, 'Could not decrypt this recording on this device.');
      return null;
    }
  }

  Future<void> fail(String id, String message) => db.update(
    'offline_audio',
    {'error': message},
    where: 'id = ? AND user_id = ?',
    whereArgs: [id, owner],
  );

  Future<void> remove(String id) => db.delete(
    'offline_audio',
    where: 'id = ? AND user_id = ?',
    whereArgs: [id, owner],
  );

  Future<bool> saveResult(String id, String text) =>
      db.transaction((txn) async {
        if (text.trim().isEmpty) return false;
        final rows = await txn.query(
          'offline_audio',
          columns: ['created_at'],
          where: 'id = ? AND user_id = ?',
          whereArgs: [id, owner],
        );
        if (rows.isEmpty) return false;
        await txn.insert('transcriptions', {
          'id': id,
          'user_id': owner,
          'raw_text': text.trim(),
          'body': text.trim(),
          'created_at': rows.single['created_at'],
          'updated_at': LocalStore.now,
        });
        await txn.delete(
          'offline_audio',
          where: 'id = ? AND user_id = ?',
          whereArgs: [id, owner],
        );
        return true;
      });

  Future<void> purge(PrivacySettings policy) => db.transaction((txn) async {
    final now = LocalStore.now;
    await txn.delete(
      'offline_audio',
      where: 'user_id = ? AND created_at < ?',
      whereArgs: [
        owner,
        now - Duration(days: policy.audioDays).inMilliseconds,
      ],
    );
    if (policy.transcriptDays > 0) {
      await txn.delete(
        'transcriptions',
        where: 'user_id = ? AND created_at < ?',
        whereArgs: [
          owner,
          now - Duration(days: policy.transcriptDays).inMilliseconds,
        ],
      );
      await txn.rawDelete(
        '''DELETE FROM audio_sessions WHERE user_id = ?
        AND NOT EXISTS (SELECT 1 FROM transcriptions WHERE session_id = audio_sessions.id)''',
        [owner],
      );
    }
  });

  Future<List<String>> reminders() async {
    final rows = await db.query(
      'workflow_actions',
      columns: ['id', 'action'],
      where: "user_id = ? AND provider = 'local'",
      whereArgs: [owner],
    );
    return [
      for (final row in rows)
        if ((jsonDecode(row['action'] as String) as Map)['kind'] == 'reminder')
          row['id'] as String,
    ];
  }

  Future<String> export() => db.transaction((txn) async {
    const tables = [
      'user_settings',
      'audio_sessions',
      'transcriptions',
      'personalization',
      'mode_library',
      'snippets',
      'context_workspaces',
      'context_entries',
      'memories',
      'workflow_actions',
      'workflow_templates',
      'offline_audio',
    ];
    return jsonEncode({
      'version': 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'data': {
        for (final table in tables)
          table: [
            for (final row in await txn.query(
              table,
              where: 'user_id = ?',
              whereArgs: [owner],
            ))
              Map.of(row)
                ..remove('ciphertext')
                ..remove('embedding')
                ..remove('cloud_embedding'),
          ],
      },
    });
  });

  Future<void> deleteWorkspace() => db.transaction((txn) async {
    for (final table in ['transcriptions', 'audio_sessions', 'user_settings']) {
      await txn.delete(table, where: 'user_id = ?', whereArgs: [owner]);
    }
    await txn.delete('users', where: 'id = ?', whereArgs: [owner]);
  });
}
