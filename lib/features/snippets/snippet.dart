class Snippet {
  const Snippet(this.id, this.title, this.shortcut, this.category, this.body);
  final String id, title, shortcut, category, body;
  static final _placeholder = RegExp(r'\{\{([a-z][a-z0-9_]{0,39})\}\}');

  factory Snippet.parse(Object? input, String id) {
    if (input is! Map) throw const FormatException('Invalid snippet.');
    String field(String key, int max, {bool empty = false}) {
      final value = input[key];
      if (value is! String ||
          value.length > max ||
          value.contains('\u0000') ||
          (!empty && value.trim().isEmpty)) {
        throw FormatException('Invalid snippet $key.');
      }
      return value.trim();
    }

    return Snippet(
      id,
      field('title', 80),
      field('shortcut', 80, empty: true),
      field('category', 60, empty: true),
      field('body', 4000),
    );
  }

  Map<String, String> toJson() => {
    'title': title,
    'shortcut': shortcut,
    'category': category,
    'body': body,
  };

  Set<String> get fields =>
      _placeholder.allMatches(body).map((m) => m[1]!).toSet();

  String expand(Map<String, String> values) =>
      body.replaceAllMapped(_placeholder, (m) {
        final value = values[m[1]];
        if (value == null || value.trim().isEmpty) {
          throw FormatException('Fill in ${m[1]}.');
        }
        return value;
      });

  static String command(String source) => source
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'[.!?]+$'), '')
      .trimRight();

  static List<Snippet> matching(List<Snippet> snippets, String spoken) {
    final value = command(spoken);
    List<Snippet> match(String phrase) => snippets
        .where(
          (item) =>
              command(item.shortcut.isEmpty ? item.title : item.shortcut) ==
              phrase,
        )
        .toList();
    final direct = match(value);
    if (direct.isNotEmpty || !value.startsWith('insert ')) return direct;
    return match(value.substring(7));
  }
}
