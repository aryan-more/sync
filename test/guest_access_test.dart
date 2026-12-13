import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/app/app.dart';
import 'package:sypha_sync/app/providers.dart';
import 'package:sypha_sync/core/draft_gateway.dart';
import 'package:sypha_sync/core/gateway_config.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/authentication/guest_identity.dart';
import 'package:sypha_sync/features/languages/language_preferences.dart';
import 'package:sypha_sync/features/languages/live_cloud_transcriber.dart';
import 'package:sypha_sync/features/offline/privacy_store.dart';
import 'package:sypha_sync/features/settings/settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late LocalStore store;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    store = await LocalStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(store.db.close);
  });

  test(
    'a local gateway is available only when the debug test origin matches',
    () {
      final local = testGateway;
      final uri = Uri.parse('http://127.0.0.1:8010/v1/transcribe');
      expect(DraftGateway(uri, 'token').available, local?.port == 8010);
      expect(
        DraftGateway(
          Uri.parse('http://example.test/v1/transcribe'),
          'token',
        ).available,
        isFalse,
      );
      if (local != null) {
        expect(
          gatewayEndpoint('', '/v1/transcribe/live', websocket: true),
          Uri.parse('ws://127.0.0.1:${local.port}/v1/transcribe/live'),
        );
      }
    },
  );

  testWidgets(
    'guest gets cloud access and can return from sign-in to the same workspace',
    (tester) async {
      final container = ProviderContainer(
        overrides: [storageProvider.overrideWith((_) async => store)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SyphaApp(),
        ),
      );
      await tester.pumpAndSettle();

      final password = find.text('Sign in with email and password');
      final hosted = find.text('Sign in with email or social account');
      expect(password, findsOneWidget);
      expect(hosted, findsOneWidget);
      await tester.ensureVisible(password);
      await tester.tap(password);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Password'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Continue as guest'));
      await tester.tap(find.text('Continue as guest'));
      await tester.pumpAndSettle();
      final session = container.read(sessionProvider);
      final guestOwner = session.owner!;
      expect(session.guest, isTrue);
      expect(session.accessToken, isNull);
      final token = await container.read(
        guestCredentialProvider(guestOwner).future,
      );
      expect(token, matches(r'^sypha_guest_[A-Za-z0-9_-]{43}$'));
      expect(container.read(cloudAccessTokenProvider), token);
      if (gatewayEndpoint('', '/v1/transcribe')?.host.isNotEmpty == true) {
        expect(container.read(multilingualGatewayProvider).available, isTrue);
        expect(container.read(liveSpeechProvider).available, isTrue);
      }

      final command = find.widgetWithText(
        TextField,
        'Search calls or enter a command',
      );
      await tester.enterText(command, 'settings');
      await tester.tap(find.byTooltip('Run command'));
      await tester.pumpAndSettle();

      final account = find.text('Sign in to an account');
      await tester.scrollUntilVisible(
        account,
        200,
        scrollable: find.descendant(
          of: find.byType(SettingsView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(account);
      await tester.pumpAndSettle();
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(password, findsOneWidget);
      expect(hosted, findsOneWidget);
      final back = find.text('Back to guest workspace');
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsView), findsOneWidget);
      expect(session.owner, guestOwner);
      expect(session.guest, isTrue);
      container.invalidate(guestCredentialProvider(guestOwner));
      expect(
        await container.read(guestCredentialProvider(guestOwner).future),
        token,
      );
    },
  );

  testWidgets('links a guest workspace from a private sync code', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [storageProvider.overrideWith((_) async => store)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const SyphaApp()),
    );
    await tester.pumpAndSettle();

    final link = find.text('Link a guest workspace');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    const code = 'sypha_guest_abcdefghijklmnopqrstuvwxyz0123456789abcdefg';
    await tester.enterText(find.byType(TextFormField).last, code);
    await tester.tap(find.text('Link workspace'));
    await tester.pumpAndSettle();

    final session = container.read(sessionProvider);
    expect(session.guest, isTrue);
    expect(session.owner, isNotNull);
    final credential = guestCredentialProvider(session.owner!);
    container.read(credential);
    await tester.pumpAndSettle();
    expect(container.read(credential).requireValue, code);
  });
}
