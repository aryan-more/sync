import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import 'voice_mode.dart';
import '../offline/privacy_store.dart';

final modeStoreProvider = FutureProvider<ModeStore?>((ref) async {
  final owner = ref.watch(sessionProvider.select((value) => value.owner));
  if (owner == null) return null;
  return ModeStore((await ref.watch(storageProvider.future)).db, owner);
});

final modesProvider = FutureProvider.autoDispose<ModeLibrary>(
  (ref) async =>
      (await (await ref.watch(modeStoreProvider.future))?.read())?.library ??
      const ModeLibrary(),
);

final modeSyncProvider = Provider<DraftGateway>(
  (ref) => DraftGateway(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_MODE_SYNC_URL'),
      '/v1/modes/sync',
    ),
    ref.watch(cloudAccessTokenProvider),
  ),
);

typedef ModeSnapshot = ({ModeLibrary library, int revision, String? synced});

class ModeStore {
  const ModeStore(this.db, this.owner);
  final Database db;
  final String owner;

  Future<ModeSnapshot> read([DatabaseExecutor? txn]) async {
    final rows = await (txn ?? db).query(
      'mode_library',
      where: 'user_id = ?',
      whereArgs: [owner],
    );
    final value = rows.firstOrNull;
    if (value == null) {
      return (library: const ModeLibrary(), revision: 0, synced: null);
    }
    return (
      library: ModeLibrary.decode(value['content'] as String),
      revision: value['synced_revision'] as int,
      synced: value['synced_content'] as String?,
    );
  }

  Future<void> update(
    ModeLibrary Function(ModeLibrary) change, {
    int? revision,
    String? synced,
    String? expectedLocal,
  }) => db.transaction((txn) async {
    final current = await read(txn);
    if (expectedLocal != null && current.library.encode() != expectedLocal) {
      throw const GatewayFailure(
        'Local modes changed during sync. Review them before trying again.',
      );
    }
    final content = ModeLibrary.decode(
      change(current.library).encode(),
    ).encode();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await txn.rawInsert(
      '''
      INSERT INTO mode_library(user_id, content, synced_revision, synced_content, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(user_id) DO UPDATE SET content = excluded.content,
        synced_revision = excluded.synced_revision, synced_content = excluded.synced_content, updated_at = excluded.updated_at
    ''',
      [
        owner,
        content,
        revision ?? current.revision,
        synced ?? current.synced,
        stamp,
        stamp,
      ],
    );
  });

  Future<ModeSnapshot> pull(DraftGateway gateway) async =>
      parse(await gateway.post({'operation': 'read'}));

  Future<void> push(DraftGateway gateway) async {
    final current = await read();
    final response = parse(
      await gateway.post({
        'operation': 'write',
        'revision': current.revision,
        'library': current.library.encode(),
      }),
    );
    await update(
      (library) => library,
      revision: response.revision,
      synced: current.library.encode(),
    );
  }

  Future<void> sync(DraftGateway gateway) async {
    final remote = await pull(gateway);
    final local = await read();
    final outgoing = local.library.encode();
    final incoming = remote.library.encode();
    if (outgoing == incoming) {
      if (remote.revision != local.revision || local.synced != incoming) {
        await update(
          (library) => library,
          revision: remote.revision,
          synced: incoming,
          expectedLocal: outgoing,
        );
      }
    } else if (local.revision == remote.revision) {
      await push(gateway);
    } else if (local.synced == outgoing ||
        (local.revision == 0 && outgoing == const ModeLibrary().encode())) {
      await update(
        (_) => remote.library,
        revision: remote.revision,
        synced: incoming,
        expectedLocal: outgoing,
      );
    } else {
      throw const GatewayFailure(
        'Modes changed locally and on another device. Review the local library before downloading.',
      );
    }
  }

  static ModeSnapshot parse(Object? value) {
    if (value is! Map ||
        value['revision'] is! int ||
        value['library'] is! String) {
      throw const GatewayFailure(
        'The server returned an invalid mode library.',
      );
    }
    return (
      library: ModeLibrary.decode(value['library'] as String),
      revision: value['revision'] as int,
      synced: value['library'] as String,
    );
  }
}
