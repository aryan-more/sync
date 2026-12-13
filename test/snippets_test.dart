import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/snippets/snippet.dart';
import 'package:sypha_sync/features/snippets/snippet_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('spoken aliases preserve ambiguity and strip speech punctuation', () {
    const a = Snippet(
      'a',
      'Sign off',
      'My email signature',
      'Email',
      'Best regards',
    );
    const b = Snippet(
      'b',
      'Professional signature',
      'my email signature',
      'Work',
      'Regards',
    );
    const c = Snippet('c', 'Agenda', 'Meeting agenda', 'Meetings', '1. Status');
    expect(Snippet.matching([a, b, c], 'My email signature.'), [a, b]);
    expect(Snippet.matching([a, b, c], 'Insert meeting agenda!'), [c]);
    expect(Snippet.matching([a, b, c], 'delete agenda'), isEmpty);
  });
  test(
    'fills variables and selection without recursively interpreting inserted text',
    () {
      const snippet = Snippet(
        'a',
        'Reply',
        '',
        'Email',
        'Hi {{name}}. Re: {{selection}} ({{date}}).',
      );
      expect(snippet.fields, {'name', 'selection', 'date'});
      expect(() => snippet.expand({'name': 'Arun'}), throwsFormatException);
      expect(
        snippet.expand({
          'name': 'Arun',
          'selection': '{{date}}',
          'date': '9 Jan',
        }),
        'Hi Arun. Re: {{date}} (9 Jan).',
      );
      expect(Snippet.parse(snippet.toJson(), 'import').title, snippet.title);
    },
  );
  test(
    'snippets persist with owner isolation and updates keep their IDs',
    () async {
      final local = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(local.db.close);
      final owner = SnippetStore(local.db, await local.enter('guest'));
      final other = SnippetStore(local.db, await local.enter('other'));
      const snippet = Snippet('id', 'Agenda', '', '', 'First draft');
      await owner.save(snippet);
      await owner.save(const Snippet('id', 'Agenda', '', '', 'Next draft'));
      expect((await owner.load()).single.body, 'Next draft');
      await expectLater(other.save(snippet), throwsA(isA<DatabaseException>()));
      await other.delete(snippet.id);
      expect(await other.load(), isEmpty);
      expect(await owner.load(), hasLength(1));
    },
  );
}
