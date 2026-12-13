import 'package:flutter_test/flutter_test.dart';
import 'package:sypha_sync/features/languages/cloud_transcriber.dart';
import 'package:sypha_sync/features/languages/language_preferences.dart';

void main() {
  test(
    'recognition, regional locale, pronunciation and output translation persist independently',
    () {
      const settings = LanguagePreferences(
        method: RecognitionMethod.automatic,
        locale: 'en_IN',
        output: TranslationOutput.bilingual,
        pronunciation: {'sypha sink': 'Sypha Sync'},
      );
      final restored = LanguagePreferences.decode(settings.encode());
      expect(restored.method, RecognitionMethod.automatic);
      expect(restored.locale, 'en_IN');
      expect(restored.preserveMixed, true);
      expect(restored.output, TranslationOutput.bilingual);
      expect(
        restored.applyPronunciation('Kal sypha sink par meeting hai.'),
        'Kal Sypha Sync par meeting hai.',
      );
      expect(
        restored.copyWith(method: RecognitionMethod.manual).output,
        TranslationOutput.bilingual,
      );
    },
  );

  test(
    'mixed-script detection preserves the text instead of translating it',
    () {
      expect(hasMixedScripts('कल meeting है'), true);
      expect(hasMixedScripts('明日ミーティングです'), false);
      expect(hasMixedScripts('Meet tomorrow'), false);
    },
  );
}
