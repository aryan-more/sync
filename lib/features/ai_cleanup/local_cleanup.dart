import 'cleanup.dart';

const _days = 'Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday';
const _numbers = [
  'zero',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
];
final _correction = RegExp(
  '\\b($_days),\\s*(?:actually|sorry,?\\s*I mean)\\s+($_days)\\b',
  caseSensitive: false,
);
final _numberWithUnit = RegExp(
  '\\b(${_numbers.join('|')})\\s+(?=(?:minutes?|hours?|kilometers?|kilograms?|percent)\\b)',
  caseSensitive: false,
);
final _compound = RegExp(
  r'\b(?:eleven|twelve|\w+teen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|million|point|and|one|two|three|four|five|six|seven|eight|nine|ten)[\s-]+$',
  caseSensitive: false,
);

/// Local English rules apply only to explicit cues and narrow forms.
String cleanLocally(String source, CleanupIntensity intensity) {
  var text = source.trim();
  if (RegExp(r'["“”\x60]').hasMatch(text)) return source;
  text = text.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  if (intensity != CleanupIntensity.light) {
    text = text.replaceAll(
      RegExp(r'\b(?:um+|uh+|erm+)\b,?[ \t]*', caseSensitive: false),
      '',
    );
    text = text.replaceAllMapped(_correction, (m) => m[2]!);
    text = text.replaceAllMapped(
      RegExp(
        r'(^|[.!?]\s+)(I|we|the|a)\s+\2\b',
        multiLine: true,
        caseSensitive: false,
      ),
      (m) => '${m[1]}${m[2]}',
    );
    text = text.replaceAll(
      RegExp(r' *\bnew paragraph[,.:][ \t]*', caseSensitive: false),
      '\n\n',
    );
  }
  if (intensity == CleanupIntensity.strong) {
    final beforeNumbers = text;
    text = text.replaceAllMapped(
      _numberWithUnit,
      (m) => _compound.hasMatch(beforeNumbers.substring(0, m.start))
          ? m[0]!
          : '${_numbers.indexOf(m[1]!.toLowerCase())} ',
    );
    text = text.replaceAllMapped(
      RegExp(
        r'(^|\n)(?:list:|bullet points:)\s*([^\n]+)',
        caseSensitive: false,
      ),
      (match) {
        final items = match[2]!.split(RegExp(r';\s*'));
        if (items.length < 2 || items.any((item) => item.trim().isEmpty)) {
          return match[0]!;
        }
        return match[1]! + items.map((item) => '• ${item.trim()}').join('\n');
      },
    );
  }
  text = text.replaceAllMapped(RegExp(r'[ \t]+([,.!?])'), (m) => m[1]!);
  text = text.trim();
  if (text.isEmpty) return source;
  text = text.replaceAllMapped(
    RegExp(r'(^|[.!?]\s+|\n+)(i\b|[a-z]{2,}(?=\s))'),
    (match) {
      final prefix = match[2]!;
      return '${match[1]}${prefix[0].toUpperCase()}${prefix.substring(1)}';
    },
  );
  if (RegExp(
        r'^(?:I|We|You|They|He|She|It)\s+\S+.*[A-Za-z0-9]$',
      ).hasMatch(text) &&
      !RegExp(
        r'\b(?:a|an|the|and|or|but|because|for|to|with|about|on|in|if|when|at)$',
        caseSensitive: false,
      ).hasMatch(text) &&
      !text.contains('://')) {
    return '$text.';
  }
  return text;
}
