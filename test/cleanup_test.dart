import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sypha_sync/features/ai_cleanup/cleanup.dart';
import 'package:sypha_sync/features/ai_cleanup/local_cleanup.dart';

void main() {
  test(
    'local cleanup resolves explicit weekday corrections and removes stutters',
    () {
      expect(
        cleanLocally(
          'um, i i need to meet John on Monday, actually Tuesday.',
          CleanupIntensity.standard,
        ),
        'I need to meet John on Tuesday.',
      );
      expect(cleanLocally('we plan to', CleanupIntensity.strong), 'We plan to');
      expect(
        cleanLocally('She said "um, I forgot."', CleanupIntensity.strong),
        'She said "um, I forgot."',
      );
    },
  );

  test('intensity controls formatting and keeps compound numbers intact', () {
    const input =
        'I waited five minutes new paragraph: list: check notes; call Sam';
    expect(cleanLocally(input, CleanupIntensity.light), '$input.');
    expect(
      cleanLocally(input, CleanupIntensity.strong),
      'I waited 5 minutes\n\n• check notes\n• call Sam',
    );
    expect(
      cleanLocally('We waited twenty one minutes.', CleanupIntensity.strong),
      'We waited twenty one minutes.',
    );
  });

  test('configured styles use authenticated HTTP and validate results', () async {
    final provider = HttpCleanup(
      Uri.https('example.test', '/v1/cleanup'),
      'test-token',
    );
    final result = await http.runWithClient(
      () => provider.rewrite(
        'We meet Tuesday.',
        OutputStyle.professional,
        CleanupIntensity.light,
      ),
      () => MockClient((request) async {
        expect(request.followRedirects, false);
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(
          request.body,
          '{"text":"We meet Tuesday.","style":"professional","intensity":"light"}',
        );
        return http.Response('{"text":"Our meeting is on Tuesday."}', 200);
      }),
    );
    expect(result, 'Our meeting is on Tuesday.');
    await expectLater(
      http.runWithClient(
        () => provider.rewrite(
          'Tuesday.',
          OutputStyle.casual,
          CleanupIntensity.standard,
        ),
        () => MockClient((_) async => http.Response('{}', 200)),
      ),
      throwsA(isA<CleanupFailure>()),
    );
  });
}
