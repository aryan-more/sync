import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/local_store.dart';
import '../history/transcript.dart';
import '../offline/privacy_store.dart';
import 'productivity_gateway.dart';

final historySyncProvider = Provider((ref) => HistorySync(ref));
final historySyncStatusProvider = StateProvider.family<String?, String>(
  (ref, _) => null,
);

class HistoryConflict implements Exception {
  const HistoryConflict();
}

typedef _Revision = ({int revision, List<Transcript> records});

class HistorySync {
  HistorySync(this.ref);
  final Ref ref;
  bool _running = false;

  Future<String> sync({bool upload = false, bool download = false}) async {
    if (_running) return 'Sync is already running.';
    _running = true;
    final owner = ref.read(sessionProvider).owner;
    try {
      final gateway = ref.read(productivityGatewayProvider('history'));
      if (owner == null || !gateway.available) {
        throw const GatewayFailure(
          'History sync needs a configured gateway and cloud access enabled.',
        );
      }
      final store = await ref.read(storageProvider.future);
      final settings = await ref.read(privacySettingsProvider.future);
      final local = await store.history(owner);
      final fingerprint = await _digest(local);
      final state = await store.db.query(
        'transcript_sync',
        where: 'user_id = ?',
        whereArgs: [owner],
      );
      final previous = state.firstOrNull;
      final remote = _read(await gateway.post({'operation': 'read'}));
      final remoteDigest = await _digest(remote.records);
      if (ref.read(sessionProvider).owner != owner ||
          !ref.read(productivityGatewayProvider('history')).available) {
        throw const GatewayFailure(
          'History sync stopped because the workspace changed.',
        );
      }
      var revision = remote.revision;
      List<Transcript>? incoming;
      if (download) {
        incoming = remote.records;
      } else if (upload ||
          (fingerprint != remoteDigest &&
              fingerprint != previous?['digest'] &&
              (remote.revision == 0 ||
                  remote.revision == previous?['revision']))) {
        final payload = _encode(local);
        if (payload.length > 1000 ||
            utf8.encode(jsonEncode(payload)).length > 3800000) {
          throw const GatewayFailure(
            'This workspace has more than 1,000 transcripts or 3.8 MB of text. Export your history before trimming it for sync.',
          );
        }
        revision = _read(
          await gateway.post({
            'operation': 'write',
            'revision': remote.revision,
            'records': payload,
          }),
        ).revision;
      } else if (fingerprint != remoteDigest &&
          remote.revision != previous?['revision']) {
        if (fingerprint == previous?['digest'] ||
            (local.isEmpty && previous == null)) {
          incoming = remote.records;
        } else {
          throw const HistoryConflict();
        }
      }
      if (ref.read(sessionProvider).owner != owner) {
        throw const GatewayFailure(
          'Sync stopped because the workspace changed.',
        );
      }
      final cutoff = settings.transcriptDays == 0
          ? null
          : DateTime.now().subtract(Duration(days: settings.transcriptDays));
      final retained = incoming
          ?.where((item) => cutoff == null || !item.date.isBefore(cutoff))
          .toList();
      await store.db.transaction((txn) async {
        if (await _digest(await store.history(owner, txn)) != fingerprint) {
          throw const HistoryConflict();
        }
        if (retained != null) await _replace(txn, owner, retained);
        await txn.insert('transcript_sync', {
          'user_id': owner,
          'revision': revision,
          'digest': retained == null ? fingerprint : await _digest(retained),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      if (retained != null) ref.invalidate(callsProvider);
      return 'History synced.';
    } finally {
      _running = false;
    }
  }

  static _Revision _read(Object? value) {
    try {
      final map = value as Map;
      return (
        revision: map['revision'] as int,
        records: [
          for (final item in map['records'] as List)
            Transcript(
              id: item['id'] as String,
              raw: item['raw'] as String,
              text: item['text'] as String,
              created: DateTime.fromMillisecondsSinceEpoch(
                item['created'] as int,
              ),
              updated: DateTime.fromMillisecondsSinceEpoch(
                item['updated'] as int,
              ),
              duration: Duration(milliseconds: item['duration'] as int),
              meeting: item['meeting'] == true,
              undoJson: jsonEncode(item['undo']),
            ),
        ],
      );
    } catch (_) {
      throw const GatewayFailure(
        'The history service returned an invalid snapshot.',
      );
    }
  }

  static List<Map<String, Object>> _encode(List<Transcript> records) {
    final sorted = records.toList()..sort((a, b) => a.id.compareTo(b.id));
    return [
      for (final item in sorted)
        {
          'id': item.id,
          'raw': item.raw,
          'text': item.text,
          'created': item.date.millisecondsSinceEpoch,
          'updated': item.updated.millisecondsSinceEpoch,
          'duration': item.duration.inMilliseconds,
          'meeting': item.meeting,
          'undo': [
            for (final step in item.cleanupUndo) [step.before, step.after],
          ],
        },
    ];
  }

  static Future<String> _digest(List<Transcript> records) async =>
      (await Sha256().hash(
        utf8.encode(jsonEncode(_encode(records))),
      )).toString();

  static Future<void> _replace(
    DatabaseExecutor db,
    String owner,
    List<Transcript> items,
  ) async {
    await db.delete('transcriptions', where: 'user_id = ?', whereArgs: [owner]);
    await db.delete('audio_sessions', where: 'user_id = ?', whereArgs: [owner]);
    final batch = db.batch();
    for (final item in items) {
      final session = item.duration > Duration.zero
          ? LocalStore.ids.v4()
          : null;
      if (session != null) {
        batch.insert('audio_sessions', {
          'id': session,
          'user_id': owner,
          'duration_ms': item.duration.inMilliseconds,
          'created_at': item.date.millisecondsSinceEpoch,
          'updated_at': item.updated.millisecondsSinceEpoch,
        });
      }
      batch.insert('transcriptions', {
        'id': item.id,
        'user_id': owner,
        'session_id': session,
        'raw_text': item.raw,
        'body': item.text,
        'cleanup_undo': item.undoJson,
        'kind': item.meeting ? 'meeting' : 'dictation',
        'created_at': item.date.millisecondsSinceEpoch,
        'updated_at': item.updated.millisecondsSinceEpoch,
      });
    }
    await batch.commit(noResult: true);
  }
}
