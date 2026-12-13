import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../offline/privacy_store.dart';
import '../../core/gateway_config.dart';
import '../recording/transcriber.dart';

final liveSpeechProvider = Provider<LiveSpeechEndpoint>((ref) {
  final canSend = ref.watch(privacySettingsProvider).valueOrNull?.canSendAudio;
  return LiveSpeechEndpoint(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_TRANSCRIBE_WS_URL'),
      '/v1/transcribe/live',
      websocket: true,
    ),
    canSend == true ? ref.watch(cloudAccessTokenProvider) : null,
  );
});

class LiveSpeechEndpoint {
  const LiveSpeechEndpoint(this.uri, this.token);

  final Uri? uri;
  final String? token;

  bool get available =>
      (uri?.scheme == 'wss' || isTestEndpoint(uri)) &&
      uri!.host.isNotEmpty &&
      uri!.userInfo.isEmpty &&
      !uri!.hasFragment &&
      token?.isNotEmpty == true;
}

class LiveCloudTranscriber implements Transcriber {
  LiveCloudTranscriber(this.endpoint, {SecurityContext? securityContext})
    : _securityContext = securityContext;

  final LiveSpeechEndpoint endpoint;
  final SecurityContext? _securityContext;
  final _recorder = AudioRecorder();
  _LiveTurn? _turn;

  static Future<WebSocket> _connect(Uri uri, String token, HttpClient client) {
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    client.findProxy = (target) {
      if (!target.isScheme(scheme) ||
          target.host != uri.host ||
          target.port != port) {
        throw const SpeechIssue(
          'The live speech gateway redirected to another address.',
        );
      }
      return 'DIRECT';
    };
    return WebSocket.connect(
      uri.replace(port: port).toString(),
      headers: {'Authorization': 'Bearer $token'},
      customClient: client,
      compression: CompressionOptions.compressionOff,
    );
  }

  @override
  Future<void> prepare() async {
    if (!endpoint.available) {
      throw const SpeechIssue(
        'Live speech needs a configured speech gateway and cloud speech enabled.',
      );
    }
    if (!await _recorder.hasPermission()) {
      throw const SpeechIssue('Allow microphone access, then try again.');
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
    if (!endpoint.available || onDevice || strictLocal) {
      throw const SpeechIssue(
        'Live transcription requires online speech access.',
      );
    }
    await cancel();
    final turn = _LiveTurn(ended, _securityContext);
    _turn = turn;
    final language = localeId?.split('_').first.toLowerCase();
    try {
      final socket = await _connect(
        endpoint.uri!,
        endpoint.token!,
        turn.client,
      ).timeout(const Duration(seconds: 9));
      if (_turn != turn) {
        await socket.close();
        return;
      }
      turn.socket = socket;
      turn.events = socket.listen(
        (frame) => _receive(turn, frame, words),
        onError: (Object _) => _failed(turn),
        onDone: () => _failed(turn),
      );
      socket.add(
        jsonEncode({
          'type': 'start',
          if (language != null && RegExp(r'^[a-z]{2,3}$').hasMatch(language))
            'language': language,
          'terms': contextualPhrases
              .where((phrase) => phrase.trim().isNotEmpty)
              .take(60)
              .map((phrase) => String.fromCharCodes(phrase.runes.take(100)))
              .toList(),
        }),
      );
      final seconds = await turn.ready.future.timeout(
        const Duration(seconds: 14),
      );
      if (_turn != turn) return;
      if (seconds == null) {
        throw SpeechIssue(turn.error ?? 'Live transcription is unavailable.');
      }
      turn.microphone = true;
      final audio = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 24000,
          numChannels: 1,
        ),
      );
      if (_turn != turn) return;
      turn.audio = audio.listen(
        (bytes) => _append(turn, bytes),
        onError: (Object _) => _failed(turn),
      );
      if (turn.error != null) {
        _failed(turn);
        return;
      }
      turn.limit = Timer(Duration(seconds: seconds), () => unawaited(stop()));
    } catch (error) {
      if (_turn != turn) return;
      await _release(turn);
      if (error is SpeechIssue) rethrow;
      throw const SpeechIssue(
        'Could not connect to live transcription. Try again.',
      );
    }
  }

  void _receive(_LiveTurn turn, Object? frame, void Function(String) words) {
    if (_turn != turn || frame is! String || frame.length > 60000) return;
    try {
      final event = jsonDecode(frame);
      switch (event) {
        case {'type': 'ready', 'max_seconds': final int seconds}
            when seconds > 0 && seconds <= 120 && !turn.ready.isCompleted:
          turn.ready.complete(seconds);
        case {'type': 'partial', 'text': final String text}:
          words(text);
        case {'type': 'final', 'text': final String text}:
          words(text);
          if (!turn.finished.isCompleted) turn.finished.complete();
        case {'type': 'error', 'message': final String message}:
          _failed(turn, message);
      }
    } on FormatException {
      _failed(turn);
    }
  }

  void _append(_LiveTurn turn, Uint8List bytes) {
    if (_turn != turn || turn.finished.isCompleted || bytes.isEmpty) return;
    final lastByte = turn.lastByte;
    final frame = lastByte == null
        ? bytes
        : Uint8List.fromList([lastByte, ...bytes]);
    final length = frame.length & ~1;
    turn.lastByte = frame.length.isOdd ? frame.last : null;
    for (var start = 0; start < length; start += 32768) {
      final end = start + 32768 < length ? start + 32768 : length;
      turn.socket?.add(Uint8List.sublistView(frame, start, end));
    }
  }

  void _failed(_LiveTurn turn, [String? message]) {
    if (_turn != turn || (turn.finished.isCompleted && turn.error == null)) {
      return;
    }
    turn.error ??=
        message ??
        'Live transcription disconnected. Your last preview is available.';
    if (!turn.ready.isCompleted) turn.ready.complete(null);
    if (!turn.finished.isCompleted) turn.finished.complete();
    if (turn.audio != null && turn.stopping == null) {
      unawaited(turn.stopping = _finish(turn));
    }
  }

  @override
  Future<void> stop() {
    final turn = _turn;
    return turn == null
        ? Future<void>.value()
        : (turn.stopping ??= _finish(turn));
  }

  Future<void> _finish(_LiveTurn turn) async {
    try {
      if (turn.microphone) {
        await _recorder.stop();
        turn.microphone = false;
      }
      if (_turn != turn) return;
      if (!turn.finished.isCompleted) {
        turn.socket?.add('{"type":"finish"}');
        await turn.finished.future.timeout(const Duration(seconds: 14));
      }
    } catch (_) {
      turn.error ??=
          'Live transcription ended. Your last preview is available.';
    } finally {
      if (_turn == turn) {
        await _release(turn);
        turn.ended(turn.error);
      }
    }
  }

  @override
  Future<void> cancel() async {
    final turn = _turn;
    if (turn != null) await _release(turn);
  }

  Future<void> _release(_LiveTurn turn) async {
    if (_turn != turn) return;
    _turn = null;
    turn.limit?.cancel();
    if (!turn.ready.isCompleted) turn.ready.complete(null);
    if (!turn.finished.isCompleted) turn.finished.complete();
    try {
      await turn.audio?.cancel();
      if (turn.microphone) await _recorder.cancel();
    } catch (_) {
      // The platform microphone may have already stopped.
    }
    try {
      await turn.socket?.close().timeout(const Duration(seconds: 2));
    } catch (_) {
      // A disconnected peer may never acknowledge the close.
    } finally {
      turn.client.close(force: true);
      unawaited(turn.events?.cancel());
    }
  }

  Future<void> dispose() async {
    await cancel();
    await _recorder.dispose();
  }
}

class _LiveTurn {
  _LiveTurn(this.ended, SecurityContext? context)
    : client = (HttpClient(context: context)
        ..connectionTimeout = const Duration(seconds: 6));
  final void Function(String?) ended;
  final ready = Completer<int?>();
  final finished = Completer<void>();
  final HttpClient client;
  WebSocket? socket;
  StreamSubscription<dynamic>? events;
  StreamSubscription<Uint8List>? audio;
  Future<void>? stopping;
  Timer? limit;
  int? lastByte;
  bool microphone = false;
  String? error;
}
