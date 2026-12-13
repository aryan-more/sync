import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:record/record.dart';
import '../../core/draft_gateway.dart';
import '../recording/transcriber.dart';
import 'language_preferences.dart';

const meetingAudioLimit = 6000000;

class CloudTranscriber implements Transcriber {
  CloudTranscriber(
    this.gateway, {
    required this.preserveMixed,
    this.hinglish = false,
    this.queueAudio,
    this.meeting = false,
    this.quality = SpeechQuality.standard,
  });
  final DraftGateway gateway;
  final bool preserveMixed, hinglish;
  final bool meeting;
  final SpeechQuality quality;
  final Future<void> Function(Uint8List)? queueAudio;
  final _recorder = AudioRecorder();
  Directory? _folder;
  Timer? _limit;
  Future<void>? _finishing;
  Future<void>? _starting;
  void Function(String)? _words;
  void Function(String?)? _ended;
  List<String> _phrases = [];
  bool _cancelled = false;
  String? detectedLanguage;
  bool mixedScripts = false;
  int queuedSegments = 0;

  @override
  Future<void> prepare() async {
    if (queueAudio == null && !gateway.available) {
      throw const SpeechIssue(
        'Automatic language recognition needs a configured speech gateway and cloud speech enabled.',
      );
    }
    if (!await _recorder.hasPermission()) {
      throw const SpeechIssue(
        'Allow microphone access in device settings, then try again.',
      );
    }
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
    _cancelled = false;
    _words = words;
    _ended = ended;
    _phrases = contextualPhrases;
    final folder = _folder = await Directory.systemTemp.createTemp(
      'sypha-audio-',
    );
    if (_cancelled) {
      await _remove(folder);
      return;
    }
    try {
      final started = _starting = _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          bitRate: 32000,
          numChannels: 1,
        ),
        path: '${folder.path}/segment.m4a',
      );
      await started;
      if (_cancelled) {
        await _recorder.cancel();
        await _remove(folder);
        return;
      }
      if (_finishing == null) {
        _limit = Timer(
          Duration(minutes: meeting ? 20 : 5),
          () => unawaited(stop()),
        );
      }
    } catch (_) {
      await _remove(folder);
      rethrow;
    }
  }

  @override
  Future<void> stop() {
    final running = _finishing;
    if (running != null) return running;
    final folder = _folder;
    if (folder == null) return Future.value();
    _limit?.cancel();
    return _finishing = _finish(folder).whenComplete(() => _finishing = null);
  }

  Future<void> _finish(Directory folder) async {
    try {
      await _starting;
      final path = await _recorder.stop();
      if (_cancelled) return;
      if (path == null) {
        throw const GatewayFailure(
          'The microphone did not produce an audio segment.',
        );
      }
      final audio = File(path);
      final byteCount = await audio.length();
      if (byteCount == 0 ||
          byteCount > (meeting ? meetingAudioLimit : 2000000)) {
        throw const GatewayFailure(
          'This audio segment could not be transcribed. Try a shorter recording.',
        );
      }
      final bytes = await audio.readAsBytes();
      if (_cancelled) return;
      final queue = queueAudio;
      if (queue != null) {
        await queue(bytes);
        queuedSegments++;
        if (!_cancelled) {
          _ended?.call('Audio saved to the encrypted offline queue.');
        }
        return;
      }
      final result = await transcribeAudio(
        gateway,
        base64Encode(bytes),
        preserveMixed: preserveMixed,
        hinglish: hinglish,
        terms: _phrases,
        meeting: meeting,
        quality: quality,
      );
      if (_cancelled) return;
      final text = result.text;
      detectedLanguage = result.language;
      mixedScripts = hasMixedScripts(text);
      _words?.call(text);
      _ended?.call(null);
    } catch (error) {
      if (!_cancelled) {
        _ended?.call(
          error is GatewayFailure
              ? error.message
              : 'The speech service could not process this segment.',
        );
      }
    } finally {
      await _remove(folder);
    }
  }

  Future<void> _remove(Directory folder) async {
    if (_folder == folder) _folder = null;
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // The recorder may have already cleaned up the segment.
    }
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
    _limit?.cancel();
    final folder = _folder;
    if (_finishing == null && folder != null) {
      try {
        await _recorder.cancel();
      } finally {
        await _remove(folder);
      }
    }
  }

  Future<void> dispose() async {
    try {
      await cancel();
    } finally {
      await _recorder.dispose();
    }
  }
}

Future<({String text, String? language})> transcribeAudio(
  DraftGateway gateway,
  String audio, {
  bool preserveMixed = true,
  bool hinglish = false,
  List<String> terms = const [],
  bool meeting = false,
  SpeechQuality quality = SpeechQuality.standard,
  String format = 'm4a',
}) async {
  final result = await gateway.post({
    'audio': audio,
    'preserve_mixed': preserveMixed,
    'hinglish': hinglish,
    'terms': terms.take(60).toList(),
    if (meeting) 'meeting': true,
    if (quality != SpeechQuality.standard) 'quality': quality.name,
    if (format != 'm4a') 'format': format,
  });
  if (result is! Map ||
      result['text'] is! String ||
      (result['text'] as String).trim().isEmpty) {
    throw const GatewayFailure('No speech was recognized in this segment.');
  }
  return (
    text: (result['text'] as String).trim(),
    language: result['language'] as String?,
  );
}

bool hasMixedScripts(String text) {
  final latin = RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(text);
  final other = RegExp(
    r'[\u0900-\u097f\u0600-\u06ff\u3040-\u30ff\u4e00-\u9fff]',
  ).hasMatch(text);
  return latin && other;
}
