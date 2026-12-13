import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sypha_sync/app/app.dart';
import 'package:sypha_sync/app/providers.dart';
import 'package:sypha_sync/core/local_store.dart';
import 'package:sypha_sync/features/authentication/password_identity.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('password credentials stay in the HTTPS request body', () async {
    const identity = PasswordIdentity(
      loginUrl: 'https://gateway.example.test/v1/auth/login',
    );
    final session = await http.runWithClient(
      () => identity.signIn('person@example.test', 'fixture passphrase'),
      () => MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url, Uri.parse(identity.loginUrl));
        expect(request.followRedirects, isFalse);
        expect(jsonDecode(request.body), {
          'email': 'person@example.test',
          'password': 'fixture passphrase',
        });
        return http.Response(
          '{"subject":"fixture","access_token":"sypha_password_fixture"}',
          200,
        );
      }),
    );
    expect(session.key, '["sypha:password","fixture"]');
    expect(session.accessToken, 'sypha_password_fixture');
  });

  testWidgets(
    'email sign-in handles bad credentials and opens the account workspace',
    (tester) async {
      final store = await LocalStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(store.db.close);
      final identity = _PasswordIdentity();
      final container = ProviderContainer(
        overrides: [
          storageProvider.overrideWith((_) async => store),
          passwordIdentityProvider.overrideWithValue(identity),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SyphaApp(),
        ),
      );
      await tester.pumpAndSettle();
      final emailSignIn = find.text('Sign in with email and password');
      await tester.ensureVisible(emailSignIn);
      await tester.tap(emailSignIn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address'),
        ' owner@example.test ',
      );
      final field = find.widgetWithText(TextFormField, 'Password');
      await tester.enterText(field, 'incorrect');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Email or password is incorrect.'), findsOneWidget);
      final visibility = find.byTooltip('Show password');
      await tester.tap(visibility);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide password'), findsOneWidget);
      await tester.enterText(field, 'fixture passphrase');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      final session = container.read(sessionProvider);
      expect(session.guest, isFalse);
      expect(session.owner, await store.enter('["sypha:password","fixture"]'));
      expect(session.accessToken, 'sypha_password_fixture');
      expect(find.text('Continue as guest'), findsNothing);
      await session.leave(store);
      expect(identity.revoked, 'sypha_password_fixture');
      expect(session.accessToken, isNull);
      await tester.pumpAndSettle();
      expect(find.text('Continue as guest'), findsOneWidget);
    },
  );
}

class _PasswordIdentity extends PasswordIdentity {
  _PasswordIdentity()
    : super(loginUrl: 'https://gateway.example.test/v1/auth/login');

  String? revoked;

  @override
  Future<PasswordSession> signIn(String email, String password) async {
    expect(email, 'owner@example.test');
    if (password == 'incorrect') {
      throw const PasswordSignInFailure('Email or password is incorrect.');
    }
    expect(password, 'fixture passphrase');
    return (
      key: '["sypha:password","fixture"]',
      accessToken: 'sypha_password_fixture',
    );
  }

  @override
  Future<void> signOut(String token) async => revoked = token;
}
