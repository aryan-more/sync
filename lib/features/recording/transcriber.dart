import 'dart:async';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

abstract interface class Transcriber {
  Future<void> prepare();
  Future<void> listen({
    required void Function(String) words,
    required void Function(String?) ended,
    List<String> contextualPhrases = const [],
    String? localeId,
    bool onDevice = false,
    bool strictLocal = false,
  });
  Future<void> stop();
  Future<void> cancel();
}

class SpeechIssue implements Exception {
  const SpeechIssue(this.message);
  final String message;
}

class DeviceTranscriber implements Transcriber {
  final _speech = SpeechToText();
  void Function(String?)? _ended;
  Completer<void>? _started;
  Completer<void>? _done;

  @override
  Future<void> prepare() async {
    final available = await _speech.initialize(
      options: [SpeechToText.androidNoBluetooth],
      onStatus: (status) {
        if (status == SpeechToText.listeningStatus) _acknowledge();
        if (status == SpeechToText.doneStatus) _finish(null);
      },
      onError: (error) => _finish(speechMessage(error.errorMsg)),
    );
    if (!available) {
      throw const SpeechIssue(
        'Allow microphone and speech recognition access in device settings, and check that a speech service is installed.',
      );
    }
  }

  void _acknowledge() {
    final started = _started;
    if (started != null && !started.isCompleted) started.complete();
  }

  void _finish(String? message) {
    _acknowledge();
    final done = _done;
    if (done == null || done.isCompleted) return;
    done.complete();
    _ended?.call(message);
  }

  @override
  Future<void> listen({
    required void Function(String) words,
    required void Function(String?) ended,
    List<String> contextualPhrases = const [],
    String? localeId,
    bool onDevice = false,
    bool strictLocal = false,
  }) async {
    if (strictLocal) {
      final supported = await const MethodChannel(
        'app.syphasync/privacy',
      ).invokeMethod<bool>('onDeviceSpeechAvailable', localeId);
      if (supported != true) {
        throw const SpeechIssue(
          'This device has no supported offline speech model for this language. You can record audio to the offline queue.',
        );
      }
    }
    _ended = ended;
    _done = Completer<void>();
    final started = _started = Completer<void>();
    await _speech.listen(
      onResult: (result) => words(result.recognizedWords),
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        autoPunctuation: true,
        contextualPhrases: contextualPhrases,
        localeId: localeId,
        onDevice: onDevice || strictLocal,
      ),
    );
    await started.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw const SpeechIssue(
        'The microphone did not start. Check your speech service and try again.',
      ),
    );
  }

  @override
  Future<void> stop() async {
    final done = _done;
    await _speech.stop();
    if (done != null) {
      await done.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    }
  }

  @override
  Future<void> cancel() async {
    _ended = null;
    _finish(null);
    await _speech.cancel();
  }
}

String speechMessage(String code) => switch (code) {
  'error_permission' || 'error_insufficient_permissions' =>
    'Allow microphone and speech recognition access in device settings, then retry.',
  'error_network' || 'error_network_timeout' || 'error_server' =>
    'Speech service unavailable. Check your connection or installed offline language.',
  'error_no_match' || 'error_speech_timeout' =>
    'No speech was recognized. Tap Resume and try again.',
  'error_audio' || 'error_busy' || 'error_recognizer_busy' =>
    'The microphone was interrupted or is in use. Resume when it is available.',
  _ =>
    'Speech recognition was interrupted. You can resume or edit the words captured so far.',
};
