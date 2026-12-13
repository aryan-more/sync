import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/local_store.dart';
import '../features/authentication/identity.dart';
import '../features/authentication/password_identity.dart';
import '../features/recording/transcriber.dart';
import '../features/history/transcript.dart';
import '../features/ai_cleanup/cleanup.dart';
import '../core/draft_gateway.dart';
import '../core/gateway_config.dart';
import '../features/writing_assistant/writer.dart';
import '../features/offline/privacy_store.dart';

final cleanupProvider = Provider<CloudCleanup>(
  (ref) => HttpCleanup(
    gatewayEndpoint(
      const String.fromEnvironment('SYPHA_CLEANUP_URL'),
      '/v1/cleanup',
    ),
    ref.watch(cloudAccessTokenProvider),
  ),
);
final writerProvider = Provider<Writer>((ref) {
  final token = ref.watch(cloudAccessTokenProvider);
  const url = String.fromEnvironment('SYPHA_WRITE_URL');
  final endpoint =
      gatewayEndpoint(url, '/v1/write') ??
      Uri.tryParse(
        const String.fromEnvironment('SYPHA_CLEANUP_URL'),
      )?.replace(path: '/v1/write', query: null, fragment: null);
  return HttpWriter(DraftGateway(endpoint, token));
});

final storageProvider = FutureProvider<LocalStore>((ref) => LocalStore.open());
final identityProvider = Provider<IdentityProvider>((ref) => HostedIdentity());
final passwordIdentityProvider = Provider<PasswordIdentity>(
  (ref) => PasswordIdentity(
    loginUrl:
        gatewayEndpoint(
          const String.fromEnvironment('SYPHA_PASSWORD_AUTH_URL'),
          '/v1/auth/login',
        )?.toString() ??
        '',
  ),
);
final speechProvider = Provider<Transcriber>((ref) => DeviceTranscriber());
final sessionProvider = ChangeNotifierProvider<WorkspaceSession>(
  (ref) => WorkspaceSession(),
);
final callsProvider = FutureProvider.autoDispose<List<Transcript>>((ref) async {
  final owner = ref.watch(sessionProvider.select((session) => session.owner));
  if (owner == null) return [];
  return (await ref.watch(storageProvider.future)).history(owner);
});

class WorkspaceSession extends ChangeNotifier {
  String? owner;
  String? accessToken;
  Future<void> Function()? _revoke;
  bool guest = true;
  ThemeMode theme = ThemeMode.system;

  Future<void> open(
    LocalStore store,
    String id, {
    required bool asGuest,
    String? token,
    Future<void> Function()? revoke,
  }) async {
    final savedTheme = await store.theme(id);
    owner = id;
    guest = asGuest;
    accessToken = token;
    _revoke = revoke;
    theme = ThemeMode.values.firstWhere(
      (value) => value.name == savedTheme,
      orElse: () => ThemeMode.system,
    );
    notifyListeners();
  }

  Future<void> changeTheme(LocalStore store, ThemeMode next) async {
    await store.setTheme(owner!, next.name);
    theme = next;
    notifyListeners();
  }

  Future<void> leave(LocalStore store) async {
    await store.signOut(owner!);
    await end();
  }

  Future<void> end() async {
    final revoke = _revoke;
    clear();
    if (revoke != null) {
      try {
        await revoke();
      } catch (_) {
        // Let the user leave locally when offline. Gateway sessions also expire.
      }
    }
  }

  void clear() {
    owner = null;
    accessToken = null;
    _revoke = null;
    theme = ThemeMode.system;
    notifyListeners();
  }
}

final bootProvider = FutureProvider<void>((ref) async {
  final store = await ref.watch(storageProvider.future);
  final id = await store.returningGuest();
  if (id != null) {
    await ref.read(sessionProvider).open(store, id, asGuest: true);
  }
});
