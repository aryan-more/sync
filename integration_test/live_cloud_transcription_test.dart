import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sypha_sync/features/languages/live_cloud_transcriber.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'mobile PCM frames produce a live preview and resolve to a final transcript',
    (_) async {
      debugPrint('TLS fixture: configuring certificates');
      final serverContext = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(_testCertificate))
        ..usePrivateKeyBytes(utf8.encode(_testKey));
      final clientContext = SecurityContext()
        ..setTrustedCertificatesBytes(utf8.encode(_testCertificate));
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        serverContext,
      );
      debugPrint('TLS fixture: listening');
      final firstFrame = Completer<List<int>>();
      final receivedSettings = Completer<Map<String, dynamic>>();
      final terminal = Completer<String?>();
      final authHeader = Completer<String?>();
      final results = <String>[];
      server.listen((request) async {
        authHeader.complete(
          request.headers.value(HttpHeaders.authorizationHeader),
        );
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((frame) {
          if (frame is String) {
            final message = jsonDecode(frame) as Map<String, dynamic>;
            if (message['type'] == 'start') {
              receivedSettings.complete(message);
              socket.add('{"type":"ready","max_seconds":15}');
            } else if (message['type'] == 'finish') {
              socket.add('{"type":"final","text":"Final mobile fixture."}');
              unawaited(socket.close());
            }
          } else if (frame is List<int> && !firstFrame.isCompleted) {
            firstFrame.complete(frame);
            socket.add('{"type":"partial","text":"Mobile"}');
          }
        });
      });
      final transcriber = LiveCloudTranscriber(
        LiveSpeechEndpoint(
          Uri(
            scheme: 'wss',
            host: '127.0.0.1',
            port: server.port,
            path: '/v1/transcribe/live',
          ),
          'qa-token',
        ),
        securityContext: clientContext,
      );
      try {
        debugPrint('TLS fixture: requesting microphone');
        await transcriber.prepare();
        debugPrint('TLS fixture: connecting');
        await transcriber.listen(
          words: results.add,
          ended: terminal.complete,
          localeId: 'en_US',
          contextualPhrases: ['Sypha Sync'],
        );
        debugPrint('TLS fixture: recorder started');
        final config = await receivedSettings.future.timeout(
          const Duration(seconds: 6),
        );
        expect(config['language'], 'en');
        expect(await authHeader.future, 'Bearer qa-token');
        expect(config['terms'], ['Sypha Sync']);
        final frame = await firstFrame.future.timeout(
          const Duration(seconds: 8),
        );
        debugPrint('TLS fixture: captured PCM');
        expect(frame.length, inInclusiveRange(2, 32768));
        expect(frame.length.isEven, isTrue);
        await Future.wait([transcriber.stop(), transcriber.stop()]);
        debugPrint('TLS fixture: recorder stopped');
        expect(results, ['Mobile', 'Final mobile fixture.']);
        expect(await terminal.future, isNull);
      } finally {
        await transcriber.dispose();
        await server.close(force: true);
      }
    },
    skip: !const bool.fromEnvironment('LIVE_SOCKET_TEST'),
    timeout: const Timeout(Duration(seconds: 45)),
  );
}

// This self-signed keypair is used only by the loopback test server.
const _testCertificate = '''
-----BEGIN CERTIFICATE-----
MIIBYDCCAQagAwIBAgIUVhjRbmDtqCJ+J2lYPi/hr6MOACQwCgYIKoZIzj0EAwIw
HTEbMBkGA1UEAwwSTG9jYWwgdGVzdCBmaXh0dXJlMB4XDTIwMDEwMTAwMDAwMFoX
DTQ1MDEwMTAwMDAwMFowHTEbMBkGA1UEAwwSTG9jYWwgdGVzdCBmaXh0dXJlMFkw
EwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEDwF6W/FIm/4vKa23gbfcvRrmMXPEFyfi
GEpRPEH7tr4HZjvH/+ho5P8CH/qoBKr0cF8+b3NjNhcwoiUyzQzg9qMkMCIwDwYD
VR0RBAgwBocEfwAAATAPBgNVHRMBAf8EBTADAQH/MAoGCCqGSM49BAMCA0gAMEUC
IBMb6hJmLHOFTNOu13vOalfQlckskuB6+ZJUV0JMrzm8AiEAw1hYD0qJXvHBWBu3
CTIJTG7ZEQfVSkfy3bGtdBUP/Jo=
-----END CERTIFICATE-----
''';
const _testKey = '''
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQglSWai5R14BjybxmS
hLIvbRAeIjQBzBB02QrHZYGlbTahRANCAAQPAXpb8Uib/i8prbeBt9y9GuYxc8QX
J+IYSlE8Qfu2vgdmO8f/6Gjk/wIf+qgEqvRwXz5vc2M2FzCiJTLNDOD2
-----END PRIVATE KEY-----
''';
