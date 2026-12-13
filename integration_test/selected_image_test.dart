import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('selected-image OCR reads text through the native adapter', (
    _,
  ) async {
    final text = await const MethodChannel(
      'app.syphasync/image_text',
    ).invokeMethod<String>('recognizeSelectedImage', base64Decode(_fixture));
    expect(text?.toLowerCase(), contains('apollo launch tomorrow'));
  });
}

// A generated PNG with black text on a white background.
const _fixture =
    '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'
    'AElFTkSuQmCC';
