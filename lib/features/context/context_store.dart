import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/local_store.dart';

enum ContextKind {
  note('Note'),
  document('Document'),
  screenshot('Screenshot'),
  vocabulary('Project vocabulary'),
  transcript('Transcript'),
  clipboard('Clipboard'),
  memory('Memory');

  const ContextKind(this.label);
  final String label;
}

class ContextEntry {
  const ContextEntry(
    this.id,
    this.title,
    this.body, {
    required this.kind,
    required this.source,
    this.project = '',
    this.expiresAt,
  });
  final String id, title, body, source, project;
  final ContextKind kind;
  final DateTime? expiresAt;

  bool expiredAt(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  factory ContextEntry.fromRow(Map<String, Object?> row) => ContextEntry(
    row['id'] as String,
    row['title'] as String,
    row['body'] as String,
    kind: ContextKind.values.byName(row['kind'] as String),
    source: row['source'] as String,
    project: row['project'] as String,
    expiresAt: row['expires_at'] is int
        ? DateTime.fromMillisecondsSinceEpoch(row['expires_at'] as int)
        : null,
  );
}

typedef ContextWorkspace = ({String id, String name});

final contextStoreProvider = FutureProvider.autoDispose<ContextStore?>((
  ref,
) async {
  final owner = ref.watch(sessionProvider.select((session) => session.owner));
  if (owner == null) return null;
  return ContextStore((await ref.watch(storageProvider.future)).db, owner);
});

class ContextStore {
  const ContextStore(this.db, this.owner);
  final Database db;
  final String owner;

  Future<List<ContextWorkspace>> workspaces() async {
    final now = LocalStore.now;
    await db.insert('context_workspaces', {
      'id': owner,
      'user_id': owner,
      'name': 'Personal',
      'created_at': now,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final rows = await db.query(
      'context_workspaces',
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'created_at',
    );
    return [
      for (final row in rows)
        (id: row['id'] as String, name: row['name'] as String),
    ];
  }

  Future<String> addWorkspace(String name) async {
    final value = name.trim();
    if (value.isEmpty || value.length > 60) {
      throw const FormatException('Enter a workspace name.');
    }
    final now = LocalStore.now;
    final id = LocalStore.ids.v4();
    await db.insert('context_workspaces', {
      'id': id,
      'user_id': owner,
      'name': value,
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<List<ContextEntry>> entries(
    String workspace, {
    bool hideExpired = false,
  }) async {
    final rows = await db.query(
      'context_entries',
      where:
          "user_id = ? AND workspace_id = ?${hideExpired ? ' AND (expires_at IS NULL OR expires_at > ?)' : ''}",
      whereArgs: [owner, workspace, if (hideExpired) LocalStore.now],
      orderBy: 'updated_at DESC',
    );
    return rows.map(ContextEntry.fromRow).toList();
  }

  Future<void> save(String workspace, ContextEntry item) =>
      db.transaction((txn) async {
        if (item.title.trim().isEmpty ||
            item.title.length > 100 ||
            item.body.trim().isEmpty ||
            item.body.length > 4000 ||
            item.source.length > 180 ||
            item.project.length > 80) {
          throw const FormatException(
            'Enter a title and up to 4,000 characters of context.',
          );
        }
        final now = LocalStore.now;
        final fields = {
          'title': item.title.trim(),
          'project': item.project.trim(),
          'kind': item.kind.name,
          'body': item.body.trim(),
          'source': item.source,
          'expires_at': item.expiresAt?.millisecondsSinceEpoch,
          'updated_at': now,
        };
        final count = await txn.update(
          'context_entries',
          fields,
          where: 'id = ? AND user_id = ? AND workspace_id = ?',
          whereArgs: [item.id, owner, workspace],
        );
        if (count == 0) {
          await txn.insert('context_entries', {
            'id': item.id,
            'workspace_id': workspace,
            'user_id': owner,
            'created_at': now,
            ...fields,
          });
        }
      });

  Future<void> remove(String workspace, String id) => db.delete(
    'context_entries',
    where: 'id = ? AND user_id = ? AND workspace_id = ?',
    whereArgs: [id, owner, workspace],
  );
}

final _terms = RegExp(r'[\p{L}\p{N}]{2,}', unicode: true);
Set<String> contextTerms(String text) =>
    _terms.allMatches(text.toLowerCase()).map((item) => item[0]!).toSet();

List<ContextEntry> rankContext(List<ContextEntry> entries, String query) {
  final wanted = contextTerms(query);
  if (wanted.isEmpty) return entries;
  final lower = query.trim().toLowerCase();
  final ranked = [
    for (final item in entries)
      (
        item: item,
        score:
            contextTerms(
              '${item.title} ${item.project} ${item.body}',
            ).intersection(wanted).length +
            (item.title.toLowerCase().contains(lower) ||
                    item.project.toLowerCase().contains(lower)
                ? 4
                : 0),
      ),
  ]..sort((a, b) => b.score.compareTo(a.score));
  return [
    for (final pair in ranked)
      if (pair.score > 0) pair.item,
  ];
}
