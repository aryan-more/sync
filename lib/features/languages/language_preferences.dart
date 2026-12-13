import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/draft_gateway.dart';
import '../../core/gateway_config.dart';
import '../personalization/writing_profile.dart';
import '../offline/privacy_store.dart';

enum RecognitionMethod { system, manual, automatic, live }

enum SpeechQuality {
  standard('Standard'),
  fast('Faster turnaround'),
  accurate('Higher accuracy'),
  speakers('Speaker labels');

  const SpeechQuality(this.label);
  final String label;
}

enum TranslationOutput {
  original('Preserve original language'),
  english('Translate to English'),
  hindi('Translate to Hindi'),
  bilingual('Original + English');

  const TranslationOutput(this.label);
  final String label;
}

const recognitionLanguages = {
  '': 'System language',
  'en_US': 'English (US)',
  'en_GB': 'English (UK)',
  'en_IN': 'English (India)',
  'hi_IN': 'Hindi',
  'hi_Latn_IN': 'Hinglish',
  'es_ES': 'Spanish (Spain)',
  'es_MX': 'Spanish (Mexico)',
  'fr_FR': 'French',
  'fr_CA': 'French (Canada)',
  'de_DE': 'German',
  'pt_BR': 'Portuguese (Brazil)',
  'pt_PT': 'Portuguese (Portugal)',
  'ar_SA': 'Arabic',
  'ja_JP': 'Japanese',
};

class LanguagePreferences {
  const LanguagePreferences({
    this.method = RecognitionMethod.system,
    this.locale = 'en_US',
    this.preserveMixed = true,
    this.output = TranslationOutput.original,
    this.pronunciation = const {},
    this.quality = SpeechQuality.standard,
  });
  final RecognitionMethod method;
  final String locale;
  final bool preserveMixed;
  final TranslationOutput output;
  final Map<String, String> pronunciation;
  final SpeechQuality quality;

  factory LanguagePreferences.decode(String encoded) {
    final data = jsonDecode(encoded) as Map;
    return LanguagePreferences(
      method: RecognitionMethod.values.firstWhere(
        (item) => item.name == data['method'],
        orElse: () => RecognitionMethod.system,
      ),
      locale: recognitionLanguages.containsKey(data['locale'])
          ? data['locale'] as String
          : 'en_US',
      preserveMixed: data['preserveMixed'] != false,
      output: TranslationOutput.values.firstWhere(
        (item) => item.name == data['output'],
        orElse: () => TranslationOutput.original,
      ),
      pronunciation: Map<String, String>.from(
        data['pronunciation'] as Map? ?? const {},
      ),
      quality: SpeechQuality.values.firstWhere(
        (item) => item.name == data['quality'],
        orElse: () => SpeechQuality.standard,
      ),
    );
  }

  String encode() => jsonEncode({
    'method': method.name,
    'locale': locale,
    'preserveMixed': preserveMixed,
    'output': output.name,
    'pronunciation': pronunciation,
    'quality': quality.name,
  });

  LanguagePreferences copyWith({
    RecognitionMethod? method,
    String? locale,
    bool? preserveMixed,
    TranslationOutput? output,
    Map<String, String>? pronunciation,
    SpeechQuality? quality,
  }) => LanguagePreferences(
    method: method ?? this.method,
    locale: locale ?? this.locale,
    preserveMixed: preserveMixed ?? this.preserveMixed,
    output: output ?? this.output,
    pronunciation: pronunciation ?? this.pronunciation,
    quality: quality ?? this.quality,
  );

  String applyPronunciation(String recognized) => Personalization(
    enabled: true,
    replacements: pronunciation,
  ).applyVocabulary(recognized);
}

final languagePreferencesProvider =
    FutureProvider.autoDispose<LanguagePreferences>((ref) async {
      final owner = ref.watch(
        sessionProvider.select((session) => session.owner),
      );
      if (owner == null) return const LanguagePreferences();
      final store = await ref.watch(storageProvider.future);
      final rows = await store.db.query(
        'user_settings',
        columns: ['recognition_settings'],
        where: 'user_id = ?',
        whereArgs: [owner],
      );
      return LanguagePreferences.decode(
        rows.single['recognition_settings'] as String,
      );
    });

Future<void> saveLanguagePreferences(
  WidgetRef ref,
  LanguagePreferences settings,
) async {
  final owner = ref.read(sessionProvider).owner;
  if (owner == null) return;
  final store = await ref.read(storageProvider.future);
  await store.db.update(
    'user_settings',
    {
      'recognition_settings': settings.encode(),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    },
    where: 'user_id = ?',
    whereArgs: [owner],
  );
  ref.invalidate(languagePreferencesProvider);
}

final multilingualGatewayProvider = Provider<DraftGateway>(
  (ref) => DraftGateway(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_TRANSCRIBE_URL'),
      '/v1/transcribe',
    ),
    ref.watch(privacySettingsProvider).valueOrNull?.canSendAudio == true
        ? ref.watch(cloudAccessTokenProvider)
        : null,
    label: 'speech service',
    timeout: const Duration(seconds: 85),
  ),
);
