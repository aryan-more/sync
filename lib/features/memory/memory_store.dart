import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import '../../core/local_store.dart';
import '../context/context_store.dart';
import '../offline/privacy_store.dart';

enum MemoryCategory {
  profile('Personal profile'),
  style('Communication preference'),
  name('Name'),
  vocabulary('Vocabulary'),
  project('Project or topic'),
  reference('Reference');

  const MemoryCategory(this.label);
  final String label;
}

typedef MemorySettings = ({bool enabled, int retention});

class MemoryEntry {
  const MemoryEntry(
    this.context,
    this.category, {
    this.vector = const [],
    this.cloud = const [],
    this.model,
  });
  final ContextEntry context;
  final MemoryCategory category;
  final List<double> vector, cloud;
  final String? model;

  factory MemoryEntry.parse(Object? value, String id) {
    if (value is! Map) throw const FormatException('Invalid memory.');
    String field(String key, int max, {bool empty = false}) {
      final text = value[key];
      if (text is! String ||
          text.length > max ||
          text.contains('\u0000') ||
          (!empty && text.trim().isEmpty)) {
        throw FormatException('Invalid memory $key.');
      }
      return text.trim();
    }

    final expires = value['expires_at'];
    if (expires != null &&
        (expires is! int || expires < 0 || expires > 8640000000000000)) {
      throw const FormatException('Invalid memory expiration.');
    }
    final parsed = MemoryCategory.values
        .where((item) => item.name == value['category'])
        .firstOrNull;
    if (parsed == null) throw const FormatException('Invalid memory category.');
    return MemoryEntry(
      ContextEntry(
        id,
        field('title', 100),
        field('body', 4000),
        kind: ContextKind.memory,
        source: field('source', 180, empty: true),
        expiresAt: expires == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(expires as int),
      ),
      parsed,
    );
  }

  Map<String, Object?> toJson() => {
    'title': context.title,
    'body': context.body,
    'source': context.source,
    'category': category.name,
    'expires_at': context.expiresAt?.millisecondsSinceEpoch,
  };

  String get indexText => '${context.title} ${context.body}';
}

final memoryStoreProvider = FutureProvider<MemoryStore?>((ref) async {
  final owner = ref.watch(sessionProvider.select((session) => session.owner));
  if (owner == null) return null;
  return MemoryStore((await ref.watch(storageProvider.future)).db, owner);
});
final memorySettingsProvider = FutureProvider.autoDispose<MemorySettings>(
  (ref) async =>
      await (await ref.watch(memoryStoreProvider.future))?.settings() ??
      (enabled: false, retention: 30),
);
final embeddingGatewayProvider = Provider<DraftGateway>(
  (ref) => DraftGateway(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_EMBEDDING_URL'),
      '/v1/embeddings',
    ),
    ref.watch(cloudAccessTokenProvider),
    label: 'embedding service',
  ),
);

class MemoryStore {
  const MemoryStore(this.db, this.owner);
  final Database db;
  final String owner;

  Future<MemorySettings> settings() async {
    final rows = await db.query(
      'user_settings',
      columns: ['memory_enabled', 'memory_retention'],
      where: 'user_id = ?',
      whereArgs: [owner],
    );
    return (
      enabled: rows.single['memory_enabled'] == 1,
      retention: rows.single['memory_retention'] as int,
    );
  }

  Future<void> setSettings(MemorySettings value) => db.update(
    'user_settings',
    {
      'memory_enabled': value.enabled ? 1 : 0,
      'memory_retention': value.retention,
      'updated_at': LocalStore.now,
    },
    where: 'user_id = ?',
    whereArgs: [owner],
  );

  Future<List<MemoryEntry>> load(
    String workspace, {
    bool current = false,
  }) async {
    final rows = await db.query(
      'memories',
      where:
          "user_id = ? AND workspace_id = ?${current ? ' AND (expires_at IS NULL OR expires_at > ?)' : ''}",
      whereArgs: [owner, workspace, if (current) LocalStore.now],
      orderBy: 'updated_at DESC',
    );
    return [
      for (final row in rows)
        MemoryEntry(
          MemoryEntry.parse(row, row['id'] as String).context,
          MemoryCategory.values.byName(row['category'] as String),
          vector: _decodeVector(row['embedding']),
          cloud: _decodeVector(row['cloud_embedding']),
          model: row['cloud_model'] as String?,
        ),
    ];
  }

  static List<double> _decodeVector(Object? value) => value is String
      ? (jsonDecode(value) as List)
            .map((item) => (item as num).toDouble())
            .toList()
      : [];

  Future<void> save(String scope, Iterable<MemoryEntry> items) =>
      db.transaction((txn) async {
        for (final item in items) {
          final parsed = MemoryEntry.parse(item.toJson(), item.context.id);
          final id = parsed.context.id;
          final where = [id, owner, scope];
          final past = (await txn.query(
            'memories',
            where: 'id = ? AND user_id = ? AND workspace_id = ?',
            whereArgs: where,
          )).firstOrNull;
          final sameText =
              past?['title'] == parsed.context.title &&
              past?['body'] == parsed.context.body;
          final now = LocalStore.now;
          final values = {
            ...parsed.toJson(),
            'embedding': jsonEncode(localEmbedding(parsed.indexText)),
            'updated_at': now,
            if (!sameText) ...{'cloud_embedding': null, 'cloud_model': null},
          };
          if (past == null) {
            await txn.insert('memories', {
              ...values,
              'id': id,
              'user_id': owner,
              'workspace_id': scope,
              'created_at': now,
            });
          } else {
            await txn.update(
              'memories',
              values,
              where: 'id = ? AND user_id = ? AND workspace_id = ?',
              whereArgs: where,
            );
          }
        }
      });

  Future<void> index(
    String scope,
    MemoryEntry item,
    ({String model, List<double> vector}) result,
  ) async {
    final updated = await db.update(
      'memories',
      {
        'cloud_embedding': jsonEncode(result.vector),
        'cloud_model': result.model,
      },
      where:
          'id = ? AND user_id = ? AND workspace_id = ? AND title = ? AND body = ?',
      whereArgs: [
        item.context.id,
        owner,
        scope,
        item.context.title,
        item.context.body,
      ],
    );
    if (updated == 0) {
      throw StateError('The memory changed before indexing finished.');
    }
  }

  Future<void> remove(String scope, String id) => db.delete(
    'memories',
    where: 'id = ? AND user_id = ? AND workspace_id = ?',
    whereArgs: [id, owner, scope],
  );

  Future<int> purgeExpired(String scope) => db.delete(
    'memories',
    where: 'user_id = ? AND workspace_id = ? AND expires_at <= ?',
    whereArgs: [owner, scope, LocalStore.now],
  );
}

List<double> localEmbedding(String source) {
  final features = List.filled(256, 0.0);
  void add(Iterable<int> codepoints, double weight) {
    var hash = 0x811c9dc5;
    for (final character in codepoints) {
      hash = ((hash ^ character) * 0x01000193) & 0xffffffff;
    }
    features[hash % features.length] += (hash & 0x100) == 0 ? weight : -weight;
  }

  for (final token in contextTerms(source)) {
    final chars = token.runes.toList();
    add(chars, 2);
    for (var index = 0; index + 2 < chars.length; index++) {
      add(chars.skip(index).take(3), .3);
    }
  }
  return normalizeEmbedding(features);
}

List<double> normalizeEmbedding(List<double> vector) {
  final scale = vector.fold(
    0.0,
    (largest, value) => math.max(largest, value.abs()),
  );
  if (scale <= 0 || !scale.isFinite) return vector;
  final scaled = vector.map((value) => value / scale).toList();
  final norm = math.sqrt(
    scaled.fold(0.0, (total, value) => total + value * value),
  );
  return scaled.map((value) => value / norm).toList();
}

List<MemoryEntry> searchMemories(
  List<MemoryEntry> items,
  String query, {
  ({String model, List<double> vector})? cloudQuery,
}) {
  if (query.trim().isEmpty) return items;
  final needle = localEmbedding(query);
  double cosine(List<double> a, List<double> b) {
    if (a.length != b.length) return 0;
    var result = 0.0;
    for (var i = 0; i < a.length; i++) {
      result += a[i] * b[i];
    }
    return result;
  }

  final ranked = [
    for (final item in items)
      (
        item: item,
        score:
            cloudQuery != null &&
                item.model == cloudQuery.model &&
                item.cloud.isNotEmpty
            ? cosine(item.cloud, cloudQuery.vector)
            : cosine(item.vector, needle),
      ),
  ]..sort((a, b) => b.score.compareTo(a.score));
  return [
    for (final item in ranked)
      if (item.score >= .13) item.item,
  ];
}

Future<({String model, List<double> vector})> embedMemory(
  DraftGateway gateway,
  String value,
) async {
  final data = await gateway.post({
    'text': String.fromCharCodes(value.runes.take(4200)),
  });
  if (data is Map && data['model'] is String && data['vector'] is List) {
    final vector = data['vector'] as List;
    if (vector.isNotEmpty &&
        vector.length <= 4096 &&
        vector.every((item) => item is num && item.isFinite)) {
      return (
        model: data['model'] as String,
        vector: normalizeEmbedding(
          vector.map((item) => (item as num).toDouble()).toList(),
        ),
      );
    }
  }
  throw const GatewayFailure('The embedding service returned invalid data.');
}
