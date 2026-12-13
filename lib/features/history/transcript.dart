import 'dart:convert';

typedef CleanupRevision = ({String before, String after});

class Transcript {
  const Transcript({
    required this.id,
    required this.raw,
    required this.text,
    required this.updated,
    this.created,
    this.duration = Duration.zero,
    this.meeting = false,
    this.undoJson = '[]',
  });
  final String id;
  final String raw;
  final String text;
  final DateTime updated;
  final DateTime? created;
  final Duration duration;
  final bool meeting;
  DateTime get date => created ?? updated;
  final String undoJson;
  List<CleanupRevision> get cleanupUndo => [
    for (final item in jsonDecode(undoJson) as List)
      (before: item[0] as String, after: item[1] as String),
  ];

  factory Transcript.fromRow(Map<String, Object?> row) => Transcript(
    id: row['id'] as String,
    raw: row['raw_text'] as String,
    text: row['body'] as String,
    undoJson: row['cleanup_undo'] as String? ?? '[]',
    updated: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
    created: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    duration: Duration(milliseconds: row['duration_ms'] as int? ?? 0),
    meeting: row['kind'] == 'meeting',
  );
}

bool matchesTranscript(Transcript call, String query) {
  final text = '${call.text}\n${call.raw}'.toLowerCase();
  final tokens = RegExp(r'"([^"]+)"|(\S+)').allMatches(query.trim());
  return tokens.every((match) {
    final phrase = match[1];
    if (phrase != null) return text.contains(phrase.toLowerCase());
    final term = match[2]!.toLowerCase();
    if (term == 'is:meeting') return call.meeting;
    if (term == 'is:edited') return call.raw.trim() != call.text.trim();
    if (term.startsWith('after:') || term.startsWith('before:')) {
      final date = DateTime.tryParse(term.split(':').last);
      if (date != null) {
        return term.startsWith('after:')
            ? !call.date.isBefore(date)
            : call.date.isBefore(date);
      }
    }
    if (term.startsWith('-') && term.length > 1) {
      return !text.contains(term.substring(1));
    }
    return text.contains(term);
  });
}
