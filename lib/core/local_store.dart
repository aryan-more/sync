import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../features/history/transcript.dart';

class LocalStore {
  LocalStore(this.db);
  final Database db;
  static const ids = Uuid();
  static int get now => DateTime.now().millisecondsSinceEpoch;

  static Future<LocalStore> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final driver = factory ?? databaseFactory;
    final location = path ?? '${await driver.getDatabasesPath()}/sypha.db';
    final migration = await rootBundle.loadString(
      'assets/migrations/001_foundation.sql',
    );
    final db = await driver.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: 11,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.rawQuery('PRAGMA secure_delete = ON');
        },
        onCreate: (db, version) async {
          for (final sql
              in migration.split(';').where((sql) => sql.trim().isNotEmpty)) {
            await db.execute(sql);
          }
          await _addUndo(db);
          await _addPersonalization(db);
          await _addModes(db);
          await _addSnippets(db);
          await _addLanguageSettings(db);
          await _addContext(db);
          await _addMemory(db);
          await _addWorkflows(db);
          await _addOffline(db);
          await _addProductivity(db);
        },
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) await _addUndo(db);
          if (oldVersion < 3) await _addPersonalization(db);
          if (oldVersion < 4) await _addModes(db);
          if (oldVersion < 5) await _addSnippets(db);
          if (oldVersion < 6) await _addLanguageSettings(db);
          if (oldVersion < 7) await _addContext(db);
          if (oldVersion < 8) await _addMemory(db);
          if (oldVersion < 9) await _addWorkflows(db);
          if (oldVersion < 10) await _addOffline(db);
          if (oldVersion < 11) await _addProductivity(db);
        },
      ),
    );
    return LocalStore(db);
  }

  static Future<void> _addUndo(Database db) => db.execute(
    "ALTER TABLE transcriptions ADD COLUMN cleanup_undo TEXT NOT NULL DEFAULT '[]'",
  );

  static Future<void> _addProductivity(Database db) async {
    await db.execute(
      "ALTER TABLE transcriptions ADD COLUMN kind TEXT NOT NULL DEFAULT 'dictation'",
    );
    await db.execute('''
      CREATE TABLE workflow_templates (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        steps TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX workflow_templates_owner ON workflow_templates(user_id, created_at DESC)',
    );
    await db.execute('''
      CREATE TABLE transcript_sync (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        revision INTEGER NOT NULL,
        digest TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _addPersonalization(Database db) => db.execute('''
    CREATE TABLE personalization (
      user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      settings TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
  ''');

  static Future<void> _addModes(Database db) => db.execute('''
    CREATE TABLE mode_library (
      user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      content TEXT NOT NULL,
      synced_revision INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
  ''');

  static Future<void> _addSnippets(Database db) async {
    await db.execute('''
      CREATE TABLE snippets (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        shortcut TEXT NOT NULL,
        category TEXT NOT NULL,
        body TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX snippets_by_owner ON snippets(user_id, category, title)',
    );
  }

  static Future<void> _addLanguageSettings(Database db) => db.execute(
    "ALTER TABLE user_settings ADD COLUMN recognition_settings TEXT NOT NULL DEFAULT '{}'",
  );

  static Future<void> _addContext(Database db) async {
    await db.execute('''
      CREATE TABLE context_workspaces (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(id, user_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE context_entries (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        workspace_id TEXT NOT NULL,
        title TEXT NOT NULL,
        project TEXT NOT NULL,
        kind TEXT NOT NULL,
        body TEXT NOT NULL,
        source TEXT NOT NULL,
        expires_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(workspace_id, user_id) REFERENCES context_workspaces(id, user_id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX context_scope ON context_entries(user_id, workspace_id, expires_at)',
    );
  }

  static Future<void> _addMemory(Database db) async {
    await db.execute(
      'ALTER TABLE user_settings ADD COLUMN memory_enabled INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'ALTER TABLE user_settings ADD COLUMN memory_retention INTEGER NOT NULL DEFAULT 30',
    );
    await db.execute('''
      CREATE TABLE memories (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        workspace_id TEXT NOT NULL,
        category TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        source TEXT NOT NULL,
        expires_at INTEGER,
        embedding TEXT NOT NULL,
        cloud_embedding TEXT,
        cloud_model TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY(workspace_id, user_id) REFERENCES context_workspaces(id, user_id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX memory_scope ON memories(user_id, workspace_id, expires_at)',
    );
  }

  static Future<void> _addWorkflows(Database db) async {
    await db.execute('''
      CREATE TABLE workflow_actions (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        provider TEXT NOT NULL,
        action TEXT NOT NULL,
        status TEXT NOT NULL,
        receipt TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX workflows_by_owner ON workflow_actions(user_id, created_at DESC)',
    );
  }

  static Future<void> _addOffline(Database db) async {
    await db.execute(
      "ALTER TABLE user_settings ADD COLUMN privacy_settings TEXT NOT NULL DEFAULT '{}'",
    );
    await db.execute('ALTER TABLE mode_library ADD COLUMN synced_content TEXT');
    await db.execute('''
      CREATE TABLE offline_audio (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        ciphertext BLOB NOT NULL,
        created_at INTEGER NOT NULL,
        last_attempt INTEGER,
        error TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX offline_audio_owner ON offline_audio(user_id, created_at)',
    );
  }

  Future<String?> returningGuest() async {
    final rows = await db.rawQuery(
      """SELECT user_id FROM user_settings JOIN users
      ON users.id = user_id WHERE identity_key = 'guest' AND resume_guest = 1""",
    );
    return rows.firstOrNull?['user_id'] as String?;
  }

  Future<String> enter(String identityKey) => db.transaction((txn) async {
    final timestamp = now;
    final rows = await txn.query(
      'users',
      columns: ['id'],
      where: 'identity_key = ?',
      whereArgs: [identityKey],
    );
    final id = rows.firstOrNull?['id'] as String? ?? ids.v4();
    if (rows.isEmpty) {
      await txn.insert('users', {
        'id': id,
        'identity_key': identityKey,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      await txn.insert('user_settings', {
        'user_id': id,
        'updated_at': timestamp,
      });
    }
    await txn.update(
      'user_settings',
      {'resume_guest': identityKey == 'guest' ? 1 : 0, 'updated_at': timestamp},
      where: 'user_id = ?',
      whereArgs: [id],
    );
    return id;
  });

  Future<void> signOut(String owner) => db.update(
    'user_settings',
    {'resume_guest': 0, 'updated_at': now},
    where: 'user_id = ?',
    whereArgs: [owner],
  );
  Future<String> theme(String owner) async =>
      (await db.query(
            'user_settings',
            where: 'user_id = ?',
            whereArgs: [owner],
          )).single['theme']
          as String;
  Future<void> setTheme(String owner, String theme) => db.update(
    'user_settings',
    {'theme': theme, 'updated_at': now},
    where: 'user_id = ?',
    whereArgs: [owner],
  );

  Future<List<Transcript>> history(
    String owner, [
    DatabaseExecutor? connection,
  ]) async => (await (connection ?? db).rawQuery(
    '''
    SELECT t.*, a.duration_ms FROM transcriptions AS t
    LEFT JOIN audio_sessions AS a ON a.id = t.session_id
    WHERE t.user_id = ? ORDER BY t.updated_at DESC, t.id DESC
  ''',
    [owner],
  )).map(Transcript.fromRow).toList();

  Future<void> save({
    required String owner,
    required String id,
    required String raw,
    required String text,
    Duration? duration,
    List<CleanupRevision>? undo,
    bool meeting = false,
  }) => db.transaction((txn) async {
    if (text.trim().isEmpty) {
      throw const FormatException('Enter some text before saving.');
    }
    final timestamp = now;
    final encodedUndo = undo == null
        ? null
        : jsonEncode([
            for (final entry in undo) [entry.before, entry.after],
          ]);
    final count = await txn.update(
      'transcriptions',
      {
        'body': text.trim(),
        'updated_at': timestamp,
        if (encodedUndo != null) 'cleanup_undo': encodedUndo,
      },
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, owner],
    );
    if (count > 0) return;
    final session = duration == null ? null : ids.v4();
    if (session != null) {
      await txn.insert('audio_sessions', {
        'id': session,
        'user_id': owner,
        'duration_ms': duration!.inMilliseconds,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
    }
    await txn.insert('transcriptions', {
      'id': id,
      'user_id': owner,
      'session_id': session,
      'raw_text': raw,
      'body': text.trim(),
      'created_at': timestamp,
      'updated_at': timestamp,
      if (meeting) 'kind': 'meeting',
      if (encodedUndo != null) 'cleanup_undo': encodedUndo,
    });
  });
}
