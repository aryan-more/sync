import 'dart:async';
import 'package:flutter/foundation.dart';
import 'transcriber.dart';

enum CaptureState {
  ready,
  requesting,
  starting,
  listening,
  stopping,
  paused,
  finished,
}

class RecordingSession extends ChangeNotifier {
  RecordingSession(this._defaultEngine);
  final Transcriber _defaultEngine;
  Transcriber? _selectedEngine;
  Transcriber get engine => _selectedEngine ?? _defaultEngine;
  CaptureState state = CaptureState.ready;
  final clock = Stopwatch();
  String? message;
  String _previous = '';
  String _partial = '';
  int _generation = 0;
  bool _disposed = false;
  bool _backgrounded = false;
  Timer? _ticker;

  String get text =>
      [_previous, _partial].where((part) => part.isNotEmpty).join(' ');
  bool get busy => [
    CaptureState.requesting,
    CaptureState.starting,
    CaptureState.stopping,
  ].contains(state);
  void _set(CaptureState next) {
    state = next;
    if (!_disposed) notifyListeners();
  }

  Future<void> start({
    List<String> contextualPhrases = const [],
    String? localeId,
    bool onDevice = false,
    bool strictLocal = false,
    Transcriber? preferredEngine,
  }) async {
    if (_backgrounded ||
        (state != CaptureState.ready && state != CaptureState.paused)) {
      return;
    }
    final generation = ++_generation;
    if (state == CaptureState.ready) _selectedEngine = preferredEngine;
    message = null;
    _previous = text;
    _partial = '';
    _set(CaptureState.requesting);
    try {
      await engine.prepare();
      if (generation != _generation || _disposed || _backgrounded) return;
      _set(CaptureState.starting);
      await engine.listen(
        contextualPhrases: contextualPhrases,
        localeId: localeId,
        onDevice: onDevice,
        strictLocal: strictLocal,
        words: (value) {
          if (generation != _generation || _disposed) return;
          _partial = value.trim();
          notifyListeners();
        },
        ended: (reason) {
          if (generation != _generation || _disposed) return;
          if (reason != null) message = reason;
          if (state == CaptureState.stopping) return;
          _freeze();
          ++_generation;
          _set(CaptureState.paused);
        },
      );
      if (generation != _generation || _disposed) return;
      if (state != CaptureState.starting) return;
      clock.start();
      _ticker = Timer.periodic(
        const Duration(seconds: 1),
        (_) => notifyListeners(),
      );
      _set(CaptureState.listening);
    } catch (e) {
      if (generation != _generation || _disposed) return;
      ++_generation;
      message = e is SpeechIssue
          ? e.message
          : 'Could not start the microphone. Check device permissions and try again.';
      try {
        await engine.cancel();
      } catch (_) {
        /* The service may have disconnected. */
      }
      _freeze();
      _set(CaptureState.paused);
    }
  }

  void _freeze() {
    clock.stop();
    _ticker?.cancel();
  }

  Future<void> stop({bool finish = false}) async {
    if (state == CaptureState.paused || state == CaptureState.ready) {
      if (finish) _set(CaptureState.finished);
      return;
    }
    if (state != CaptureState.listening && state != CaptureState.starting) {
      return;
    }
    _freeze();
    _set(CaptureState.stopping);
    try {
      await engine.stop();
    } catch (_) {
      message =
          'The speech service disconnected. Your last preview is available.';
      try {
        await engine.cancel();
      } catch (_) {
        /* Already disconnected. */
      }
    }
    ++_generation;
    _set(finish ? CaptureState.finished : CaptureState.paused);
  }

  Future<void> cancelCapture() async {
    ++_generation;
    _freeze();
    _set(CaptureState.stopping);
    try {
      await engine.cancel();
    } catch (_) {
      /* The audio service may already be stopped. */
    }
    _set(CaptureState.paused);
  }

  void foreground(
    bool visible, {
    bool discardUnsubmitted = false,
    String? pauseMessage,
  }) {
    _backgrounded = !visible;
    if (visible) return;
    if (state == CaptureState.requesting) {
      ++_generation;
      message = 'Recording paused when you left the app.';
      _set(CaptureState.paused);
    } else if (state == CaptureState.listening ||
        state == CaptureState.starting) {
      message =
          pauseMessage ??
          (discardUnsubmitted
              ? 'Recording paused. The unfinished segment was discarded.'
              : 'Recording paused when you left the app.');
      unawaited(discardUnsubmitted ? cancelCapture() : stop());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _freeze();
    if ([
      CaptureState.listening,
      CaptureState.starting,
      CaptureState.stopping,
    ].contains(state)) {
      unawaited(engine.cancel().catchError((_) {}));
    }
    super.dispose();
  }
}
