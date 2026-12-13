import '../../core/draft_gateway.dart';

enum WritingAction {
  compose('Write from intent'),
  rewrite('Rewrite'),
  expand('Expand'),
  shorten('Make concise'),
  professional('Make professional'),
  friendly('Make friendly'),
  grammar('Fix grammar'),
  simplify('Explain simply'),
  translate('Translate'),
  summarize('Summarize'),
  clarity('Improve clarity'),
  continuation('Continue writing');

  const WritingAction(this.label);
  final String label;
  bool get needsCreative => this == expand || this == continuation;
}

enum DraftFormat {
  message('Message'),
  email('Email'),
  whatsapp('WhatsApp'),
  sms('SMS'),
  social('Social post'),
  document('Document'),
  meeting('Meeting summary'),
  task('Task description'),
  response('Professional response');

  const DraftFormat(this.label);
  final String label;
}

typedef Draft = ({String title, String body});

class WritingRequest {
  const WritingRequest({
    required this.source,
    required this.action,
    required this.format,
    this.language,
    this.versions = 1,
    this.creative = false,
    this.includeOriginal = false,
    this.preferences = const [],
    this.instruction = '',
    this.editingRequest = '',
    this.modelProfile = '',
    this.context = const [],
  });
  final String source;
  final WritingAction action;
  final DraftFormat format;
  final String? language;
  final int versions;
  final bool creative;
  final bool includeOriginal;
  final List<String> preferences;
  final String instruction, modelProfile, editingRequest;
  final List<({String source, String text})> context;

  Map<String, Object?> toJson() => {
    'text': source,
    'action': action.name,
    'format': format.name,
    'language': language,
    'versions': versions,
    'creative': creative,
    'include_original': includeOriginal,
    'preferences': preferences,
    'instruction': instruction,
    'editing_request': editingRequest,
    'model_profile': modelProfile,
    if (context.isNotEmpty)
      'context': [
        for (final item in context) {'source': item.source, 'text': item.text},
      ],
  };
}

abstract interface class Writer {
  bool get available;
  Future<List<Draft>> write(WritingRequest request);
}

class HttpWriter implements Writer {
  const HttpWriter(this.gateway);
  final DraftGateway gateway;

  @override
  bool get available => gateway.available;

  @override
  Future<List<Draft>> write(WritingRequest request) async {
    if (request.source.runes.length > 12000) {
      throw const GatewayFailure(
        'The writing service accepts up to 12,000 characters.',
      );
    }
    final response = await gateway.post(request.toJson());
    if (response is Map && response['drafts'] is List) {
      final drafts = response['drafts'] as List;
      if (drafts.length == request.versions &&
          drafts.every(
            (item) =>
                item is Map &&
                item['title'] is String &&
                item['body'] is String &&
                (item['body'] as String).trim().isNotEmpty &&
                (item['body'] as String).length <= 25000 &&
                (item['title'] as String).length <= 480,
          )) {
        return [
          for (final item in drafts)
            (title: item['title'] as String, body: item['body'] as String),
        ];
      }
    }
    throw const GatewayFailure(
      'The writing service returned an invalid draft.',
    );
  }
}
