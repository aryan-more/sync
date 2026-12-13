import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/core/draft_gateway.dart';
import 'package:sypha_sync/features/modes/mode_store.dart';
import 'package:sypha_sync/features/modes/voice_mode.dart';
import 'package:sypha_sync/features/writing_assistant/writer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('templates configure distinct writing styles and output formats', () {
    expect(voiceTemplates, hasLength(10));
    expect(
      voiceTemplates.firstWhere((mode) => mode.id == 'email').format,
      DraftFormat.email,
    );
    expect(
      voiceTemplates.firstWhere((mode) => mode.id == 'meeting').action,
      WritingAction.summarize,
    );
    expect(
      voiceTemplates.firstWhere((mode) => mode.id == 'coding').instructions,
      contains('identifiers'),
    );
  });

  test(
    'mode sync pulls a remote edit and preserves concurrent edits',
    () async {
      final db = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.db.close);
      final store = ModeStore(db.db, await db.enter('guest'));
      final gateway = _ModeGateway();
      await store.update((_) => const ModeLibrary(active: 'email'));
      await store.sync(gateway);
      expect(gateway.library.active, 'email');
      gateway.edit(const ModeLibrary(active: 'meeting'));
      await store.sync(gateway);
      expect((await store.read()).library.active, 'meeting');
      await store.update((_) => const ModeLibrary(active: 'coding'));
      gateway.edit(const ModeLibrary(active: 'email'));
      await expectLater(store.sync(gateway), throwsA(isA<GatewayFailure>()));
      expect((await store.read()).library.active, 'coding');
      expect(gateway.library.active, 'email');
    },
  );

  test(
    'custom configuration round-trips without conflicting with templates or shortcuts',
    () {
      const mode = VoiceMode(
        'engineering',
        'Engineering',
        'Internal notes',
        'code',
        onDevice: true,
        locale: 'en_IN',
        shortcut: 'engineering',
        model: 'fast',
        words: ['SIP'],
      );
      final stored = ModeLibrary.decode(
        const ModeLibrary(active: 'engineering', custom: [mode]).encode(),
      );
      expect(stored.current.words, ['SIP']);
      expect(stored.current.locale, 'en_IN');
      expect(stored.current.onDevice, true);
      expect(stored.current.model, 'fast');
      expect(stored.current.duplicate('copied').shortcut, isEmpty);
      final duplicate = mode.duplicate('duplicate', keepShortcut: true);
      expect(
        () =>
            ModeLibrary.decode(ModeLibrary(custom: [mode, duplicate]).encode()),
        throwsFormatException,
      );
    },
  );

  test(
    'saved modes and sync revision belong to a single local account',
    () async {
      final db = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.db.close);
      final owner = ModeStore(db.db, await db.enter('guest'));
      final other = ModeStore(db.db, await db.enter('other'));
      final custom = voiceTemplates[1].duplicate(
        LocalStore.ids.v4(),
        name: 'Work email',
      );
      await owner.update(
        (_) => ModeLibrary(active: custom.id, custom: [custom]),
        revision: 7,
      );
      final reopen = ModeStore(db.db, owner.owner);
      expect((await reopen.read()).library.current.name, 'Work email');
      expect((await reopen.read()).revision, 7);
      expect((await other.read()).library.custom, isEmpty);
      expect((await other.read()).revision, 0);
    },
  );
}

class _ModeGateway extends DraftGateway {
  _ModeGateway() : super(null, null);

  int revision = 0;
  ModeLibrary library = const ModeLibrary();

  void edit(ModeLibrary next) {
    library = next;
    revision++;
  }

  @override
  Future<Object?> post(Map<String, Object?> payload) async {
    if (payload['operation'] == 'write') {
      expect(payload['revision'], revision);
      edit(ModeLibrary.decode(payload['library'] as String));
    }
    return {'revision': revision, 'library': library.encode()};
  }
}
