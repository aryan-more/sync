import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/history/transcript.dart';
import '../features/history/insights_view.dart';
import '../features/history/meetings_view.dart';
import '../features/context/context_view.dart';
import '../features/memory/memory_view.dart';
import '../features/languages/languages_view.dart';
import '../features/modes/modes_view.dart';
import '../features/onboarding/welcome.dart';
import '../features/personalization/personalization_view.dart';
import '../features/recording/studio.dart';
import '../features/settings/settings.dart';
import '../features/snippets/snippets_view.dart';
import '../features/writing_assistant/composer.dart';
import '../features/workflows/workflows_view.dart';
import '../features/offline/offline_sync.dart';
import '../features/offline/privacy_view.dart';
import '../features/productivity/history_sync_view.dart';
import '../features/productivity/subscription_view.dart';
import '../features/productivity/catalog_view.dart';
import 'providers.dart';
import 'theme.dart';
import 'workspace.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final session = ref.read(sessionProvider);
  final router = GoRouter(
    initialLocation: '/calls',
    refreshListenable: session,
    redirect: (_, state) {
      final welcome = state.uri.path == '/welcome';
      final fromGuest = state.uri.queryParameters['from'] == 'guest';
      if (session.owner == null) {
        return welcome && !fromGuest ? null : '/welcome';
      }
      return welcome && !(session.guest && fromGuest) ? '/calls' : null;
    },
    routes: [
      GoRoute(
        path: '/welcome',
        builder: (_, state) =>
            Welcome(fromGuest: state.uri.queryParameters['from'] == 'guest'),
      ),
      ShellRoute(
        builder: (_, state, child) =>
            Workspace(path: state.uri.path, body: child),
        routes: [
          for (final path in destinations.keys)
            GoRoute(
              path: path,
              pageBuilder: (_, state) => NoTransitionPage(
                key: state.pageKey,
                child: switch (path) {
                  '/settings' => const SettingsView(),
                  '/modes' => const ModesView(),
                  '/knowledge' => const KnowledgeView(),
                  '/memory' => const MemoryView(),
                  '/insights' => const InsightsView(),
                  '/meetings' => const MeetingsView(),
                  '/library' => const CatalogView(),
                  '/workflows' => WorkflowsView(
                    initialCommand: state.extra as String? ?? '',
                  ),
                  '/snippets' => SnippetsView(
                    initialCommand: state.uri.queryParameters['query'] ?? '',
                  ),
                  _ => WorkspaceHistory(home: path == '/home'),
                },
              ),
            ),
        ],
      ),
      GoRoute(path: '/record', builder: (_, _) => const Studio()),
      GoRoute(
        path: '/record-meeting',
        builder: (_, _) => const Studio(meeting: true),
      ),
      GoRoute(
        path: '/edit-meeting',
        redirect: (_, state) => state.extra is String ? null : '/meetings',
        builder: (_, state) =>
            Studio(meeting: true, imported: state.extra as String),
      ),
      GoRoute(
        path: '/meeting-notes',
        redirect: (_, state) =>
            state.extra is ({String transcript, bool actions})
            ? null
            : '/meetings',
        builder: (_, state) {
          final input = state.extra as ({String transcript, bool actions});
          return Composer(
            selection: input.transcript,
            meeting: true,
            actionItems: input.actions,
          );
        },
      ),
      GoRoute(
        path: '/offline-record',
        builder: (_, _) => const Studio(queueOnly: true),
      ),
      GoRoute(path: '/privacy', builder: (_, _) => const PrivacyView()),
      GoRoute(
        path: '/history-sync',
        builder: (_, _) => const HistorySyncView(),
      ),
      GoRoute(
        path: '/subscription',
        builder: (_, _) => const SubscriptionView(),
      ),
      GoRoute(
        path: '/select-memory',
        builder: (_, state) => MemoryView(
          picker: state.extra is ContextPickerArgs
              ? state.extra as ContextPickerArgs
              : (workspace: null, query: ''),
        ),
      ),
      GoRoute(
        path: '/remember',
        redirect: (_, state) => state.extra is String ? null : '/memory',
        builder: (_, state) => MemoryView(seed: state.extra as String),
      ),
      GoRoute(
        path: '/select-context',
        builder: (_, state) => KnowledgeView(
          picker: state.extra is ContextPickerArgs
              ? state.extra as ContextPickerArgs
              : (workspace: null, query: ''),
        ),
      ),
      GoRoute(path: '/languages', builder: (_, _) => const LanguagesView()),
      GoRoute(
        path: '/translate',
        builder: (_, state) => Composer(
          selection: state.extra is String ? state.extra as String : null,
          translation: true,
        ),
      ),
      GoRoute(
        path: '/insert-snippet',
        builder: (_, state) => SnippetsView(
          insertion: true,
          selection: state.extra is String ? state.extra as String : '',
        ),
      ),
      GoRoute(
        path: '/dictate-intent',
        builder: (_, _) => const Studio(captureOnly: true),
      ),
      GoRoute(
        path: '/write',
        builder: (_, state) => Composer(
          selection: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: '/personalization',
        builder: (_, _) => const PersonalizationView(),
      ),
      GoRoute(
        path: '/edit',
        redirect: (_, state) =>
            state.extra is String || state.extra is Transcript
            ? null
            : '/calls',
        builder: (_, state) => state.extra is Transcript
            ? Studio(existing: state.extra as Transcript)
            : Studio(imported: state.extra as String),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class SyphaApp extends ConsumerWidget {
  const SyphaApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boot = ref.watch(bootProvider);
    final light = workspaceTheme(Brightness.light);
    final dark = workspaceTheme(Brightness.dark);
    return boot.when(
      data: (_) => OfflineSyncObserver(
        child: MaterialApp.router(
          title: 'Sypha Sync',
          debugShowCheckedModeBanner: false,
          theme: light,
          darkTheme: dark,
          themeMode: ref.watch(
            sessionProvider.select((session) => session.theme),
          ),
          routerConfig: ref.watch(routerProvider),
        ),
      ),
      loading: () => MaterialApp(
        theme: light,
        darkTheme: dark,
        debugShowCheckedModeBanner: false,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      error: (_, _) => MaterialApp(
        theme: light,
        darkTheme: dark,
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: OutlinedButton(
              onPressed: () {
                ref.invalidate(storageProvider);
                ref.invalidate(bootProvider);
              },
              child: const Text('Retry opening local storage'),
            ),
          ),
        ),
      ),
    );
  }
}
