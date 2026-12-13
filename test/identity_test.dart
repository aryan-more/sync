import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sypha_sync/features/authentication/identity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const identity = HostedIdentity(
    issuer: 'https://login.example.test',
    client: 'mobile',
    userInfo: 'https://login.example.test/userinfo',
  );
  const channel = MethodChannel('crossingthestreams.io/flutter_appauth');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'authorizeAndExchangeCode');
          return {'accessToken': 'test-token'};
        });
  });
  test('unconfigured or insecure providers cannot initiate login', () async {
    const unsafe = HostedIdentity(
      issuer: 'https://login.example.test',
      client: 'mobile',
      userInfo: 'http://login.example.test/me',
    );
    expect(unsafe.configured, false);
    await expectLater(unsafe.signIn(), throwsStateError);
  });
  test('verified issuer and subject form the owner key', () async {
    final key = await http.runWithClient(
      identity.signIn,
      () => MockClient((request) async {
        expect(request.url.toString(), identity.userInfo);
        expect(request.headers['Authorization'], 'Bearer test-token');
        return http.Response('{"sub":"account-42"}', 200);
      }),
    );
    expect(key.key, '["https://login.example.test","account-42"]');
    expect(key.accessToken, 'test-token');
  });
  test('invalid token or missing subject cannot unlock a workspace', () async {
    for (final status in [401, 200]) {
      await expectLater(
        http.runWithClient(
          identity.signIn,
          () => MockClient((_) async => http.Response('{}', status)),
        ),
        status == 401 ? throwsStateError : throwsFormatException,
      );
    }
  });
}
