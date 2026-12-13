import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import 'writing_profile.dart';

final personalizationStoreProvider = FutureProvider<PersonalizationStore?>((
  ref,
) async {
  final owner = ref.watch(sessionProvider.select((value) => value.owner));
  if (owner == null) return null;
  final store = await ref.watch(storageProvider.future);
  return PersonalizationStore(store.db, owner);
});

final personalizationProvider = FutureProvider.autoDispose<Personalization>(
  (ref) async =>
      await (await ref.watch(personalizationStoreProvider.future))?.load() ??
      const Personalization(),
);

class PersonalizationStore {
  PersonalizationStore(this.db, this.owner);
  final Database db;
  final String owner;

  Future<Personalization> load([DatabaseExecutor? txn]) async {
    final rows = await (txn ?? db).query(
      'personalization',
      columns: ['settings'],
      where: 'user_id = ?',
      whereArgs: [owner],
    );
    final json = rows.firstOrNull?['settings'] as String?;
    return json == null
        ? const Personalization()
        : Personalization.decode(json);
  }

  Future<void> update(Personalization Function(Personalization) apply) =>
      db.transaction((txn) async {
        final data = Personalization.decode(
          apply(await load(txn)).encode(),
        ).encode();
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        await txn.rawInsert(
          '''
      INSERT INTO personalization(user_id, settings, created_at, updated_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(user_id) DO UPDATE SET settings = excluded.settings, updated_at = excluded.updated_at
    ''',
          [owner, data, timestamp, timestamp],
        );
      });
}
