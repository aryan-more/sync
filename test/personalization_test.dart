import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/personalization/personalization_store.dart';
import 'package:sypha_sync/features/personalization/writing_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'vocabulary matches whole phrases and applies the longest rule only once',
    () {
      const data = Personalization(
        enabled: true,
        words: ['Sypha Sync', 'OpenAI', 'नमस्ते'],
        replacements: {
          'sypha sink': 'Sypha Sync',
          'sypha': 'Another word',
          'sink': 'basin',
        },
      );
      const input = 'I tested sypha sink and openai alongside OpenAIOps.';
      expect(
        data.applyVocabulary(input),
        'I tested Sypha Sync and OpenAI alongside OpenAIOps.',
      );
      expect(data.copyWith(enabled: false).applyVocabulary(input), input);
      expect(data.copyWith(correct: false).applyVocabulary(input), input);
      expect(data.applyVocabulary('नमस्तेवाला'), 'नमस्तेवाला');
    },
  );

  test('learned phrases need repeated examples and profiles stay distinct', () {
    const professional = WritingProfile.professional;
    const casual = WritingProfile.casual;
    const one = Personalization(
      enabled: true,
      samples: {
        professional: ['Please find attached the agenda.'],
        casual: ['Hey how are things?'],
      },
    );
    expect(
      one.hints(professional),
      isNot(contains(contains('please find attached'))),
    );
    final two = one.copyWith(
      samples: {
        ...one.samples,
        professional: [
          ...one.samples[professional]!,
          'Please find attached my proposal.',
        ],
      },
    );
    expect(two.hints(professional), contains(contains('please find attached')));
    expect(
      two.hints(casual),
      isNot(contains(contains('please find attached'))),
    );
    final imported = Personalization.decode(two.encode());
    expect(imported.hints(professional), two.hints(professional));
    expect(imported.copyWith(samples: {}).hints(professional), isEmpty);
    expect(imported.copyWith(enabled: false).hints(professional), isEmpty);
    expect(
      () => Personalization.decode('{"version":2}'),
      throwsFormatException,
    );
  });

  test(
    'profile updates serialize and failed validation does not overwrite data',
    () async {
      final store = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.db.close);
      final guest = PersonalizationStore(store.db, await store.enter('guest'));
      final other = PersonalizationStore(store.db, await store.enter('other'));
      expect((await guest.load()).enabled, false);
      await Future.wait([
        guest.update((state) => state.copyWith(enabled: true)),
        guest.update((state) => state.copyWith(words: ['Sypha Sync'])),
      ]);
      expect((await guest.load()).enabled, true);
      expect((await guest.load()).words, ['Sypha Sync']);
      expect((await other.load()).words, isEmpty);
      await expectLater(
        guest.update((state) => state.copyWith(words: [''])),
        throwsFormatException,
      );
      expect((await guest.load()).words, ['Sypha Sync']);
    },
  );
}
