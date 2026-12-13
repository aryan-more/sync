import '../../core/draft_gateway.dart';

enum OutputStyle {
  raw('Raw transcription'),
  clean('Clean transcription'),
  professional('Professional'),
  casual('Casual'),
  concise('Concise'),
  detailed('Detailed');

  const OutputStyle(this.label);
  final String label;
}

enum CleanupIntensity { light, standard, strong }

abstract interface class CloudCleanup {
  bool get available;
  Future<String> rewrite(
    String source,
    OutputStyle style,
    CleanupIntensity intensity, {
    List<String> preferences = const [],
  });
}

class CleanupFailure implements Exception {
  const CleanupFailure(this.message);
  final String message;
}

class HttpCleanup implements CloudCleanup {
  HttpCleanup(Uri? endpoint, String? token)
    : gateway = DraftGateway(endpoint, token);
  final DraftGateway gateway;

  @override
  bool get available => gateway.available;

  @override
  Future<String> rewrite(
    String source,
    OutputStyle style,
    CleanupIntensity intensity, {
    List<String> preferences = const [],
  }) async {
    if (source.runes.length > 12000) {
      throw const CleanupFailure(
        'Cloud cleanup accepts up to 12,000 characters at a time.',
      );
    }
    try {
      final response = await gateway.post({
        'text': source,
        'style': style.name,
        'intensity': intensity.name,
        if (preferences.isNotEmpty) 'preferences': preferences,
      });
      final result = response is Map ? response['text'] : null;
      if (result is! String || result.trim().isEmpty || result.length > 48000) {
        throw const CleanupFailure('Cloud cleanup returned an invalid result.');
      }
      return result.trim();
    } on GatewayFailure catch (error) {
      throw CleanupFailure(error.message);
    }
  }
}
