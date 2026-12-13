import 'dart:async';
import 'package:sypha_sync/features/recording/transcriber.dart';

class ScriptedSpeech implements Transcriber {
  Completer<void>? permission;
  Completer<void>? startup;
  String? failure;
  String? finalWords;
  int starts = 0;
  int stops = 0;
  int cancels = 0;
  List<String> bias = [];
  late void Function(String) words;
  late void Function(String?) ended;
  @override
  Future<void> prepare() async {
    if (permission != null) await permission!.future;
    if (failure != null) throw SpeechIssue(failure!);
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
    starts++;
    bias = contextualPhrases;
    this.words = words;
    this.ended = ended;
    if (startup != null) await startup!.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    if (finalWords != null) words(finalWords!);
    ended(null);
  }

  @override
  Future<void> cancel() async {
    cancels++;
  }
}
