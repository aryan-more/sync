import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:sypha_sync/features/recording/recording_session.dart';
import 'package:sypha_sync/features/recording/transcriber.dart';
import 'support/scripted_speech.dart';

void main() {
  late ScriptedSpeech engine;
  late RecordingSession session;
  setUp(() {
    engine = ScriptedSpeech();
    session = RecordingSession(engine);
  });
  tearDown(() => session.dispose());

  test('permission denial can be retried without losing the draft', () async {
    engine.failure = 'Permission denied';
    await session.start();
    expect(engine.starts, 0);
    expect(session.message, 'Permission denied');
    expect(session.state, CaptureState.paused);
    engine.failure = null;
    await session.start();
    expect(engine.starts, 1);
  });
  test('late permission after background cannot start capture', () async {
    engine.permission = Completer();
    final pending = session.start();
    session.foreground(false);
    engine.permission!.complete();
    await pending;
    session.foreground(true);
    expect(engine.starts, 0);
    expect(session.state, CaptureState.paused);
  });
  test(
    'partial results replace previews, pause drains finals and resume appends once',
    () async {
      await session.start();
      await session.start();
      expect(engine.starts, 1);
      engine.words('team');
      engine.words('team update');
      final stale = engine.words;
      engine.finalWords = 'Team update.';
      await session.stop();
      stale('late words');
      expect(session.text, 'Team update.');
      await session.start();
      engine.words('Next week.');
      engine.finalWords = null;
      await session.stop(finish: true);
      stale('ignored');
      expect(session.text, 'Team update. Next week.');
      expect(session.clock.isRunning, false);
    },
  );
  test(
    'interruption during startup cannot restart the microphone clock',
    () async {
      engine.startup = Completer();
      final pending = session.start();
      await Future<void>.delayed(Duration.zero);
      session.foreground(false);
      engine.startup!.complete();
      await pending;
      expect(session.clock.isRunning, false);
      expect(engine.stops, 1);
      expect(session.state, CaptureState.paused);
    },
  );
  test(
    'phone and network interruptions retain partial results for editing',
    () async {
      await session.start();
      engine.words('Bonjour कल');
      engine.ended(speechMessage('error_network'));
      expect(session.message, contains('connection'));
      expect(session.state, CaptureState.paused);
      await session.start();
      engine.words('meeting');
      engine.ended(speechMessage('error_audio'));
      expect(session.message, contains('microphone'));
      await session.stop(finish: true);
      expect(session.text, 'Bonjour कल meeting');
    },
  );
  test(
    'background stops once and returning never resumes automatically',
    () async {
      await session.start();
      engine.words('Keep this');
      session.foreground(false);
      session.foreground(false);
      await Future<void>.delayed(Duration.zero);
      session.foreground(true);
      expect(engine.stops, 1);
      expect(engine.starts, 1);
      expect(session.text, 'Keep this');
      expect(session.state, CaptureState.paused);
    },
  );
  test(
    'large series of partials retains only latest hypothesis per segment',
    () async {
      await session.start();
      for (var n = 0; n < 10000; n++) {
        engine.words('phrase $n');
      }
      expect(session.text, 'phrase 9999');
    },
  );
}
