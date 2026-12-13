import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import 'snippet.dart';
import '../offline/privacy_store.dart';

final snippetStoreProvider = FutureProvider<SnippetStore?>((ref) async {
  final owner = ref.watch(sessionProvider.select((session) => session.owner));
  if (owner == null) return null;
  return SnippetStore((await ref.watch(storageProvider.future)).db, owner);
});
final snippetsProvider = FutureProvider.autoDispose<List<Snippet>>(
  (ref) async =>
      await (await ref.watch(snippetStoreProvider.future))?.load() ?? [],
);
final teamSnippetGatewayProvider = Provider<DraftGateway>(
  (ref) => DraftGateway(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_TEAM_SNIPPET_URL'),
      '/v1/snippets/team',
    ),
    ref.watch(cloudAccessTokenProvider),
  ),
);

class SnippetStore {
  const SnippetStore(this.db, this.owner);
  final Database db;
  final String owner;

  Future<List<Snippet>> load() async {
    final rows = await db.query(
      'snippets',
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'category COLLATE NOCASE, title COLLATE NOCASE',
    );
    return rows.map((row) => Snippet.parse(row, row['id'] as String)).toList();
  }

  Future<void> save(Snippet snippet) => db.transaction((txn) async {
    final validated = Snippet.parse(snippet.toJson(), snippet.id);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final columns = {...validated.toJson(), 'updated_at': stamp};
    final result = await txn.update(
      'snippets',
      columns,
      where: 'id = ? AND user_id = ?',
      whereArgs: [validated.id, owner],
    );
    if (result == 0) {
      await txn.insert('snippets', {
        ...columns,
        'id': validated.id,
        'user_id': owner,
        'created_at': stamp,
      });
    }
  });

  Future<void> delete(String id) => db.delete(
    'snippets',
    where: 'id = ? AND user_id = ?',
    whereArgs: [id, owner],
  );
}

typedef TeamSnippet = ({String team, Snippet snippet, bool owned});

class TeamSnippets {
  const TeamSnippets(this.gateway);
  final DraftGateway gateway;

  Future<({List<String> teams, List<TeamSnippet> snippets})> load() async {
    final value = await gateway.post({'operation': 'list'});
    if (value is! Map ||
        value['teams'] is! List ||
        value['snippets'] is! List) {
      throw const GatewayFailure('Team snippets returned an invalid result.');
    }
    return (
      teams: (value['teams'] as List).cast<String>(),
      snippets: [
        for (final data in value['snippets'] as List)
          (
            team: data['team'] as String,
            snippet: Snippet.parse(data['snippet'], data['id'] as String),
            owned: data['owned'] == true,
          ),
      ],
    );
  }

  Future<void> publish(String team, Snippet snippet) async {
    await gateway.post({
      'operation': 'publish',
      'team': team,
      'id': snippet.id,
      'snippet': snippet.toJson(),
    });
  }

  Future<void> delete(TeamSnippet item) async {
    await gateway.post({
      'operation': 'delete',
      'team': item.team,
      'id': item.snippet.id,
    });
  }
}
