import 'dart:convert';

enum WritingProfile {
  professional('Professional'),
  casual('Casual');

  const WritingProfile(this.label);
  final String label;
}

class Personalization {
  const Personalization({
    this.enabled = false,
    this.correct = true,
    this.words = const [],
    this.replacements = const {},
    this.samples = const {},
  });

  final bool enabled, correct;
  final List<String> words;
  final Map<String, String> replacements;
  final Map<WritingProfile, List<String>> samples;

  Personalization copyWith({
    bool? enabled,
    bool? correct,
    List<String>? words,
    Map<String, String>? replacements,
    Map<WritingProfile, List<String>>? samples,
  }) => Personalization(
    enabled: enabled ?? this.enabled,
    correct: correct ?? this.correct,
    words: words ?? this.words,
    replacements: replacements ?? this.replacements,
    samples: samples ?? this.samples,
  );

  String encode() => jsonEncode({
    'version': 1,
    'enabled': enabled,
    'correct': correct,
    'words': words,
    'replacements': replacements,
    'samples': {
      for (final entry in samples.entries) entry.key.name: entry.value,
    },
  });

  factory Personalization.decode(String source) {
    final json = jsonDecode(source);
    if (json is! Map ||
        json['version'] != 1 ||
        json['enabled'] is! bool ||
        json['correct'] is! bool) {
      throw const FormatException(
        'Choose a Sypha Sync personalization export.',
      );
    }
    final rules = json['replacements'];
    final samples = json['samples'];
    if (rules is! Map || rules.length > 250 || samples is! Map) {
      throw const FormatException('Vocabulary or writing samples are invalid.');
    }
    return Personalization(
      enabled: json['enabled'] as bool,
      correct: json['correct'] as bool,
      words: entries(json['words'], limit: 250, length: 100),
      replacements: {
        for (final rule in rules.entries)
          entries([rule.key], limit: 1, length: 100).single.toLowerCase():
              entries([rule.value], limit: 1, length: 240).single,
      },
      samples: {
        for (final profile in WritingProfile.values)
          if (samples.containsKey(profile.name))
            profile: entries(samples[profile.name], limit: 12, length: 1200),
      },
    );
  }

  static List<String> entries(
    Object? values, {
    required int limit,
    required int length,
  }) {
    if (values is! List || values.length > limit) {
      throw const FormatException('Too many entries.');
    }
    final checked = <String>[];
    for (final value in values) {
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > length ||
          value.contains('\u0000')) {
        throw FormatException(
          'Use non-empty entries up to $length characters.',
        );
      }
      checked.add(value.trim());
    }
    return checked.toSet().toList();
  }

  String applyVocabulary(String draft) {
    if (!enabled || !correct) return draft;
    final terms = {
      for (final word in words) word.toLowerCase(): word,
      ...replacements,
    };
    if (terms.isEmpty) return draft;
    final phrases = terms.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final pattern = RegExp(
      '(?<![\\p{L}\\p{N}_])(?:${phrases.map(RegExp.escape).join('|')})(?![\\p{L}\\p{N}_])',
      caseSensitive: false,
      unicode: true,
    );
    return draft.replaceAllMapped(
      pattern,
      (match) => terms[match[0]!.toLowerCase()] ?? match[0]!,
    );
  }

  List<String> hints(WritingProfile profile) {
    final examples = samples[profile] ?? const [];
    if (!enabled || examples.isEmpty) return [];
    final sentences = examples
        .expand((example) => example.split(RegExp(r'(?<=[.!?])\s+')))
        .where((sentence) => sentence.trim().isNotEmpty)
        .toList();
    final wordCounts = sentences.map(
      (sentence) => sentence.trim().split(RegExp(r'\s+')).length,
    );
    final average = wordCounts.reduce((a, b) => a + b) / sentences.length;
    final usesDash = examples.where((sample) => sample.contains('—')).length;
    final endings = examples
        .where((sample) => sample.trimRight().endsWith('.'))
        .length;
    final expressions = <String, int>{};
    for (final example in examples) {
      final tokens = example.trim().split(RegExp(r'\s+'));
      if (tokens.length < 3) continue;
      final opening = tokens.take(3).join(' ').toLowerCase();
      if (opening.length <= 60 &&
          RegExp(r'^[a-z]+(?: [a-z]+){2}$').hasMatch(opening)) {
        expressions.update(opening, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    return [
      'Typically uses ${average <= 12
          ? 'short'
          : average >= 23
          ? 'long'
          : 'medium-length'} sentences.',
      if (usesDash > examples.length / 2)
        'Often uses em dashes to separate clauses.',
      if (endings > examples.length / 2)
        'Usually ends a message with a period.',
      for (final entry
          in expressions.entries.where((entry) => entry.value >= 2).take(3))
        'Preferred opening when appropriate: “${entry.key}”.',
    ];
  }
}
